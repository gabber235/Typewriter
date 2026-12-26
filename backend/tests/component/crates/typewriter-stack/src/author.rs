//! Mints the game requirements' author: a user in the TYPEWRITER account that writes content into
//! the stack Realm, publishes it and acts in the game as an open tab, as the stack owner does from
//! the panel. Its grants are the owner's organization member grants of those routes, taken from the
//! generated transport grants, so they follow the route declarations. The user is signed with the
//! account's key, so it needs no auth callout.

use std::path::{Path, PathBuf};

use anyhow::{Context as _, Result, anyhow, bail};
use nats_broker::{Permission, Permissions};
use nkeys::KeyPair;
use serde::Serialize;
use wasmcloud_utils::transport::{
    ConnectionSession, GrantSet, OrganizationActorScope, RealmServiceScope, SubjectToken,
};
use wasmcloud_utils::transport_routes::{
    OrganizationActorRole, RealmServiceRole, panel_reply_inbox_prefix, service_reply_inbox_prefix,
};

use crate::broker::{StackKeys, creds_file, user_jwt, write_private};
use crate::provision::Provisioned;
use crate::session::connection_session;

/// The request addresses of the Realm routes the author calls: the authored state a setup edits
/// over, the commit of that edit, the publication review whose candidate it publishes, the
/// publish, and the events it causes and the panes it opens as a tab. `{user}` stands for the owner's token.
const AUTHORED_ROUTES: &[&str] = &[
    "editor.authoring.state.query",
    "editor.authoring.edit.commit.user.{user}",
    "editor.authoring.publication.query",
    "editor.authoring.publish",
    "event.emit.user.{user}",
    "view.watch.user.{user}",
];

#[derive(clap::Args)]
pub struct AuthorArgs {
    /// The stack's state directory.
    #[arg(long)]
    state: PathBuf,
}

/// What `author` minted, written to `author.json` in the stack's state directory.
#[derive(Serialize)]
struct Minted {
    /// The `.creds` file the author connects with.
    creds: String,
    /// The prefix of the author's reply inboxes; a client creates its inboxes below it.
    inbox: String,
    /// The same for its stored requests. It ends with the service the author sends them as.
    stored_inbox: String,
    /// The owner's subject token, which the author's commit subject names.
    user: String,
}

/// The owner and the connection session an author of the stack acts as.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Author {
    /// The owner's subject token.
    pub owner: String,
    /// The organization's subject token.
    pub organization: String,
    /// The bound Realm the game content belongs to.
    pub realm: String,
    /// The author's connection session, which its reply inbox names.
    pub session: String,
}

impl Author {
    /// The reply inbox prefix the Realm answers a panel connection of the owner on.
    pub fn inbox(&self) -> Result<String> {
        Ok(panel_reply_inbox_prefix(
            &self
                .owner
                .as_str()
                .try_into()
                .map_err(|error| anyhow!("{error}"))?,
            &self.connection_session()?,
        ))
    }

    /// The service reply prefix required by stored routes.
    pub fn stored_inbox(&self) -> Result<String> {
        let service = self
            .service()?
            .parse::<SubjectToken>()
            .map_err(|error| anyhow!("{error}"))?;
        Ok(service_reply_inbox_prefix(&service))
    }

    /// The service the author takes part in the Realm as.
    fn service(&self) -> Result<String> {
        Ok(format!(
            "game_author_{}",
            self.connection_session()?.as_str()
        ))
    }

    /// The owner's organization member publish grants of [`AUTHORED_ROUTES`] and of its presence,
    /// and its replies below its own inbox. Fails when the generated grants hold no request subject for one of
    /// them, which means a route was renamed or no longer admits organization members.
    pub fn permissions(&self) -> Result<Permissions> {
        let mut member = GrantSet::default();
        OrganizationActorScope::from_tokens(&self.owner, &self.organization)
            .map_err(|error| anyhow!("{error}"))?
            .grant(
                OrganizationActorRole::OrganizationMember,
                &self.connection_session()?,
                &mut member,
            );
        let mut publish = AUTHORED_ROUTES
            .iter()
            .map(|address| {
                let suffix = format!(".realm.{}", address.replace("{user}", &self.owner));
                let granted: Vec<&String> = member
                    .publish
                    .iter()
                    .filter(|subject| {
                        subject.starts_with("service.to.") && subject.ends_with(&suffix)
                    })
                    .collect();
                match granted.as_slice() {
                    [subject] => Ok((*subject).clone()),
                    [] => bail!("organization members are granted no Realm request `{address}`"),
                    _ => {
                        bail!("organization members are granted several Realm requests `{address}`")
                    }
                }
            })
            .collect::<Result<Vec<_>>>()?;
        let presence = member
            .publish
            .iter()
            .find(|subject| subject.starts_with("typewriter.presence.organization."))
            .context("organization members are granted no presence")?;
        publish.push(presence.clone());
        let views = member
            .subscribe
            .iter()
            .find(|subject| subject.ends_with(&format!(".realm.view.changed.user.{}", self.owner)))
            .context("organization members are granted no changes of their panes")?
            .clone();
        let mut participant = GrantSet::default();
        RealmServiceScope::from_tokens(&self.organization, &self.realm, &self.service()?)
            .map_err(|error| anyhow!("{error}"))?
            .grant(RealmServiceRole::RealmParticipant, &mut participant);
        for route in ["stored.follow", "stored.commit"] {
            let suffix = format!(".realm.{route}.service.{}", self.service()?);
            let subject = participant
                .publish
                .iter()
                .find(|subject| subject.ends_with(&suffix))
                .with_context(|| format!("realm participants are granted no `{route}`"))?;
            publish.push(subject.clone());
        }
        publish.extend(self.report_reads(&participant)?);
        Ok(Permissions {
            publish: Permission {
                allow: publish,
                deny: Vec::new(),
            },
            subscribe: Permission {
                allow: vec![
                    format!("{}.>", self.inbox()?),
                    format!("{}.>", self.stored_inbox()?),
                    views,
                ],
                deny: Vec::new(),
            },
            resp: None,
        })
    }

    /// What a participant may publish to follow the producer rows of the observations bucket, which
    /// hold each engine's report of its publication, and to read no other row.
    fn report_reads(&self, participant: &GrantSet) -> Result<Vec<String>> {
        let stream = format!("KV_observations_{}", self.realm);
        let rows = format!("$KV.observations_{}.", self.realm);
        let follow = format!("$JS.API.CONSUMER.CREATE.{stream}.*.{rows}");
        [
            format!("$JS.API.STREAM.INFO.{stream}"),
            follow.clone(),
            format!("$JS.API.CONSUMER.DELETE.{stream}."),
            format!("$JS.FC.{stream}."),
        ]
        .iter()
        .map(|prefix| {
            let granted = participant
                .publish
                .iter()
                .find(|subject| subject.starts_with(prefix.as_str()))
                .with_context(|| format!("realm participants are granted no `{prefix}`"))?;
            Ok(match granted.strip_prefix(&format!("{follow}*")) {
                Some(rest) => format!("{follow}producer{rest}"),
                None => granted.clone(),
            })
        })
        .collect()
    }

    fn connection_session(&self) -> Result<ConnectionSession> {
        self.session
            .parse::<ConnectionSession>()
            .map_err(|error| anyhow!("{error}"))
    }
}

pub async fn run(args: AuthorArgs) -> Result<()> {
    let provisioned = Provisioned::read_from(&args.state)?;
    let author = Author {
        owner: provisioned.owner_token,
        organization: provisioned.organization,
        realm: crate::bind::bound_realm(&args.state)?,
        session: connection_session()?.as_str().to_owned(),
    };
    let keys = StackKeys::of_stack(&args.state)?;
    let account = KeyPair::from_seed(&keys.typewriter)?;
    let user = KeyPair::new_user();
    let jwt = user_jwt(&account, &user, "author", author.permissions()?, false)?;
    let creds = args.state.join("author.creds");
    write_private(&creds, &creds_file(&jwt, &user.seed()?))?;
    write_minted(
        &args.state,
        &Minted {
            creds: creds.display().to_string(),
            inbox: author.inbox()?,
            stored_inbox: author.stored_inbox()?,
            user: author.owner.clone(),
        },
    )
}

fn write_minted(state: &Path, minted: &Minted) -> Result<()> {
    let text = serde_json::to_string_pretty(minted)?;
    std::fs::write(state.join("author.json"), &text).context("cannot write author.json")?;
    println!("{text}");
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use async_nats::jetstream::{self, consumer};
    use futures_util::StreamExt as _;
    use typewriter_component_test::broker::Connection;

    use crate::test_support::AuthoredBroker;

    /// The service the author of an [`AuthoredBroker`] sends its stored requests as.
    const SERVICE: &str = "game_author_fedcba9876543210fedcba9876543210";

    #[tokio::test]
    async fn the_author_edits_publishes_and_acts_as_a_tab_in_its_organizations_realm() {
        let stack = AuthoredBroker::start().await;
        let realm = "service.to.r1.organization.acme.realm.editor.authoring";
        let subjects = [
            format!("{realm}.state.query"),
            format!("{realm}.edit.commit.user.user_ada"),
            format!("{realm}.publication.query"),
            format!("{realm}.publish"),
            format!("service.to.r1.organization.acme.realm.stored.follow.service.{SERVICE}"),
            format!("service.to.r1.organization.acme.realm.stored.commit.service.{SERVICE}"),
            "service.to.r1.organization.acme.realm.event.emit.user.user_ada".to_owned(),
            "service.to.r1.organization.acme.realm.view.watch.user.user_ada".to_owned(),
            "typewriter.presence.organization.acme.user.user_ada".to_owned(),
        ];
        for subject in &subjects {
            stack.answer(subject).await;
        }
        let author = stack.author().await;
        let stored_author = stack.stored_author().await;

        for subject in subjects {
            let connection = if subject.contains(".stored.") {
                &stored_author
            } else {
                &author
            };
            let reply = connection.request(subject.clone(), "".into()).await;
            assert_eq!(&reply.unwrap().payload[..], b"answer", "{subject}");
        }
    }

    #[tokio::test]
    async fn the_author_follows_what_the_engines_of_its_realm_report() {
        const ROW: &str = "$KV.observations_r1.producer._._.engine_one.run";
        let stack = AuthoredBroker::start().await;
        let realm = jetstream::new(stack.admin.clone());
        realm
            .create_stream(jetstream::stream::Config {
                name: "KV_observations_r1".into(),
                subjects: vec!["$KV.observations_r1.>".into()],
                storage: jetstream::stream::StorageType::Memory,
                ..Default::default()
            })
            .await
            .unwrap();
        realm
            .publish(ROW, "report".into())
            .await
            .unwrap()
            .await
            .unwrap();
        let author = stack.stored_author().await;

        let rows = jetstream::new(author.clone())
            .get_stream("KV_observations_r1")
            .await
            .unwrap()
            .create_consumer(consumer::push::OrderedConfig {
                name: Some("reader".into()),
                deliver_subject: author.new_inbox(),
                filter_subject: "$KV.observations_r1.producer.*.*.engine_one.*".into(),
                deliver_policy: consumer::DeliverPolicy::LastPerSubject,
                ..Default::default()
            })
            .await
            .unwrap();
        let mut reports = rows.messages().await.unwrap();
        let report = tokio::time::timeout(Duration::from_secs(10), reports.next())
            .await
            .expect("the author hears no report")
            .unwrap()
            .unwrap();

        assert_eq!(
            (&*report.subject, &report.payload[..]),
            (ROW, &b"report"[..])
        );
    }

    #[tokio::test]
    async fn the_broker_refuses_the_author_any_other_route_and_any_other_organizations_realm() {
        let stack = AuthoredBroker::start().await;
        let forbidden = [
            "service.to.r1.organization.acme.realm.editor.authoring.type.commit",
            "service.to.r1.organization.acme.realm.editor.authoring.compiled.query",
            "service.to.r1.organization.globex.realm.editor.authoring.edit.commit.user.user_ada",
            "service.to.r1.organization.acme.realm.editor.authoring.edit.commit.user.user_bob",
            "cloud.to.user.user_ada.organization.acme.topology.configure",
            "service.to.r1.organization.acme.realm.stored.purge.service.game_author_fedcba9876543210fedcba9876543210",
            "service.to.r1.organization.acme.realm.stored.commit.service.engine_one",
            "service.to.r2.organization.acme.realm.stored.commit.service.game_author_fedcba9876543210fedcba9876543210",
            "service.to.r1.organization.globex.realm.stored.follow.service.game_author_fedcba9876543210fedcba9876543210",
            "service.to.r1.organization.acme.realm.event.emit.user.user_bob",
            "service.to.r1.organization.acme.realm.view.watch.user.user_bob",
            "typewriter.presence.organization.acme.user.user_bob",
            "$JS.API.CONSUMER.CREATE.KV_observations_r1.reader.$KV.observations_r1.mirror._._.engine.*",
            "$JS.API.CONSUMER.CREATE.KV_observations_r2.reader.$KV.observations_r2.producer._._.engine.*",
            "$JS.API.DIRECT.GET.KV_observations_r1.$KV.observations_r1.producer._._.engine.run",
            "$KV.observations_r1.producer._._.engine.run",
        ];

        for subject in forbidden {
            let mut author = Connection::open(&stack.account, &stack.author_credentials())
                .await
                .unwrap();
            author.publish(subject, None, "").await.unwrap();
            assert!(
                author.publish_was_refused().await,
                "the broker let the author publish {subject}"
            );
        }
    }
}
