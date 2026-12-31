//! Panel grants checked against subjects and consumer names written out by hand. These are a
//! deliberate oracle independent of the transport generator, so a generator change that alters a
//! grant fails here instead of updating the expectation with it.

use super::AuthTypewriterPermissions;
use json_matcher::assert_jm;
use typewriter_component_test::{
    access::{
        PANEL_POLICY, SESSION, assert_consumer_grant, member_grants, permits, request_permissions,
        sign_in, sign_in_with_claims, sign_in_without_email,
    },
    prelude::*,
};
use wasmcloud_utils::skir::base::access::v1::permission::GetEntityPermissionResponse;

#[component_test(AuthTypewriterPermissions)]
async fn panel_login_stores_the_profile_and_a_later_login_updates_it(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    request_permissions(
        context,
        PANEL_POLICY,
        &sign_in(ada().token(), "Ada Byron", None),
    )
    .await?;
    request_permissions(
        context,
        PANEL_POLICY,
        &sign_in(ada().token(), "Ada Lovelace", None),
    )
    .await?;

    assert_jm!(
        context
            .database()?
            .read("SELECT name, email, avatar_url FROM ONLY $user", &[("user", ada().id())])
            .await?,
        {
            "name": "Ada Lovelace",
            "email": "panel@example.test",
            "avatar_url": "https://example.test/avatar.png"
        }
    );
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn people_without_an_email_can_sign_in_and_are_stored_without_one(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    for (person, name) in [(ada(), "Ada Lovelace"), (grace(), "Grace Hopper")] {
        let grant = request_permissions(
            context,
            PANEL_POLICY,
            &sign_in_without_email(person.token(), name),
        )
        .await?;
        assert_eq!(grant.tags, [format!("user:{}", person.token())]);

        assert_jm!(
            context
                .database()?
                .read("SELECT name, email FROM ONLY $user", &[("user", person.id())])
                .await?,
            { "name": name, "email": null }
        );
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn panel_login_records_who_signed_in_but_not_their_profile(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let claims = serde_json::json!({
        "sub": ada().token(),
        "name": "Ada Lovelace",
        "preferred_username": "private-username",
        "email": "private-email@example.test",
        "groups": ["private-group"],
        "avatar": "private-avatar",
        "avatar_url": "https://example.test/private-avatar.png",
        "discord": {
            "id": "discord-id",
            "username": "private-discord-name",
            "email": "private-discord@example.test",
            "roles": ["private-discord-role"]
        }
    });
    let request = sign_in_with_claims(claims, Some(acme().id()));
    request_permissions(context, PANEL_POLICY, &request).await?;

    context
        .wait_for_span("handle-message", std::time::Duration::from_secs(2))
        .await?;
    let telemetry = context.recorded_telemetry()?;
    for expected in [
        &format!("auth.entity.id={}", ada().token()),
        "auth.entity.name=Ada Lovelace",
        "auth.entity.discord_id=discord-id",
        "auth.entity.organization_id=",
        "auth.permissions.organization_access=",
    ] {
        assert!(telemetry.contains(expected), "`{expected}` is not recorded");
    }
    let recorded: Vec<&str> = telemetry
        .lines()
        .filter(|line| line.contains("private-"))
        .collect();
    assert!(recorded.is_empty(), "recorded {recorded:#?}");
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
#[case::an_email_another_account_has(
    serde_json::json!({ "sub": "user_grace", "email": "private-email@example.test" }),
    &["auth.entity.id=user_grace", "another account has this email"]
)]
#[case::a_claim_of_the_wrong_type(
    serde_json::json!({ "sub": "user_grace", "groups": "private-group" }),
    &["Data error at line 1"]
)]
async fn a_refused_panel_login_records_why_but_not_the_profile(
    context: &mut TestContext<AuthTypewriterPermissions>,
    claims: serde_json::Value,
    reasons: &'static [&'static str],
) -> TestResult {
    context
        .database()?
        .query_json("CREATE user:user_ada SET email = 'private-email@example.test'")
        .await?;

    let reply: GetEntityPermissionResponse = context
        .request(PANEL_POLICY, &sign_in_with_claims(claims, None))
        .await?;
    assert!(
        matches!(reply, GetEntityPermissionResponse::InternalError(_)),
        "{reply:?}"
    );

    context
        .wait_for_span("handle-message", std::time::Duration::from_secs(2))
        .await?;
    let telemetry = context.recorded_telemetry()?;
    assert!(!telemetry.contains("private-"), "{telemetry}");
    for reason in reasons {
        assert!(
            telemetry.contains(reason),
            "`{reason}` is not in {telemetry}"
        );
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn panel_login_grants_personal_subjects_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let grant = request_permissions(
        context,
        PANEL_POLICY,
        &sign_in(ada().token(), "Ada Lovelace", None),
    )
    .await?;

    assert_eq!(grant.tags, ["user:user_ada"]);
    let permissions = &grant.permissions;
    assert!(permits(
        &permissions.publish,
        "cloud.to.user.user_ada.organization.create"
    ));
    assert!(permits(
        &permissions.subscribe,
        &format!("_INBOX.user_ada.{SESSION}.reply")
    ));
    assert_consumer_grant(
        &permissions.publish.allow,
        ada(),
        None,
        "user_organizations_changed",
        "cloud.from.user.user_ada.organizations.changed",
    );
    assert_consumer_grant(
        &permissions.publish.allow,
        ada(),
        None,
        "user_join_requests_changed",
        "cloud.from.user.user_ada.join_requests.changed",
    );
    for foreign in [
        "cloud.to.user.user_grace.organization.create",
        "cloud.to.user.user_ada.organization.acme.members.update",
        "$SYS.REQ.USER.AUTH",
    ] {
        assert!(
            !permits(&permissions.publish, foreign),
            "{foreign} is granted"
        );
    }
    assert!(!permits(
        &permissions.subscribe,
        &format!("_INBOX.user_grace.{SESSION}.reply")
    ));
    assert!(
        permissions
            .publish
            .allow
            .iter()
            .chain(&permissions.subscribe.allow)
            .all(|subject| !subject.contains('>'))
    );
    // Replies to the panel stream without credit, so a panel connection never answers a message:
    // a response permission would let it publish once to any reply subject it names.
    assert!(permissions.response.is_none());
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn a_subject_with_nats_separators_is_refused(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let reply: GetEntityPermissionResponse = context
        .request(PANEL_POLICY, &sign_in("user_ada.>", "Ada Lovelace", None))
        .await?;

    assert!(
        matches!(reply, GetEntityPermissionResponse::InternalError(_)),
        "{reply:?}"
    );
    assert_jm!(
        context
            .database()?
            .query_json("RETURN count(SELECT id FROM user)")
            .await?,
        0
    );
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn nonmember_cannot_gain_organization_permissions_or_tag(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    seed_organization(context, &acme(), ada(), &[]).await?;

    let grant = request_permissions(
        context,
        PANEL_POLICY,
        &sign_in(grace().token(), "Grace Hopper", Some(acme().id())),
    )
    .await?;

    assert_eq!(grant.tags, ["user:user_grace"]);
    assert!(!permits(
        &grant.permissions.publish,
        "cloud.to.user.user_grace.organization.acme.members.watch"
    ));
    assert!(!permits(
        &grant.permissions.publish,
        "service.to.quests.organization.acme.realm.editor.catalog.fetch"
    ));
    assert!(
        grant
            .permissions
            .subscribe
            .allow
            .iter()
            .all(|subject| !subject.contains(".organization.acme."))
    );
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn member_reaches_every_route_of_its_organization_and_nothing_of_another(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    seed_organization(context, &acme(), ada(), &[]).await?;

    let permissions = member_grants(context, ada(), &acme()).await?;

    let realm = "service.to.quests.organization.acme.realm";
    for subject in [
        "cloud.to.user.user_ada.organization.acme.roles.watch".to_owned(),
        "cloud.to.user.user_ada.organization.acme.members.update".to_owned(),
        "cloud.to.user.user_ada.organization.acme.members.remove".to_owned(),
        "cloud.to.user.user_ada.organization.acme.services.bind".to_owned(),
        "cloud.to.user.user_ada.organization.acme.topology.watch".to_owned(),
        "cloud.to.user.user_ada.organization.acme.topology.configure".to_owned(),
        format!("{realm}.event.emit.user.user_ada"),
        format!("{realm}.view.watch.user.user_ada"),
        format!("{realm}.editor.catalog.fetch"),
        format!("{realm}.editor.collection.read"),
        format!("{realm}.editor.formula.complete"),
        format!("{realm}.editor.formula.display"),
        format!("{realm}.editor.formula.explain"),
        format!("{realm}.editor.formula.fix"),
        format!("{realm}.editor.formula.types"),
        format!("{realm}.editor.content.types"),
        format!("{realm}.editor.capability.command.invoke"),
        format!("{realm}.editor.creation.prepare"),
        format!("{realm}.editor.authoring.state.query"),
        format!("{realm}.editor.authoring.history.query"),
        format!("{realm}.editor.authoring.edit.commit.user.user_ada"),
        format!("{realm}.editor.authoring.edit.undo.user.user_ada"),
        format!("{realm}.editor.authoring.submission.query.user.user_ada"),
        format!("{realm}.editor.authoring.publish"),
        format!("{realm}.evidence.read.user.user_ada"),
        format!("{realm}.editor.authoring.compiled.query"),
        format!("{realm}.shared.blob.fetch"),
        format!("{realm}.shared.blob.store"),
        "typewriter.presence.organization.acme.user.user_ada".to_owned(),
    ] {
        assert!(
            permits(&permissions.publish, &subject),
            "a member cannot publish {subject}"
        );
    }
    for subject in [
        "cloud.from.organization.acme.services.watch",
        "cloud.from.organization.acme.topology.watch",
        "service.from.quests.organization.acme.realm.editor.catalog.invalidate",
        "service.from.quests.organization.acme.realm.editor.authoring.changed",
        "service.to.quests.organization.acme.realm.view.changed.user.user_ada",
        "typewriter.presence.organization.acme.user.user_grace",
    ] {
        assert!(
            permits(&permissions.subscribe, subject),
            "a member cannot subscribe {subject}"
        );
    }
    assert_consumer_grant(
        &permissions.publish.allow,
        ada(),
        Some("acme"),
        "organization_members_changed",
        "cloud.from.organization.acme.members.changed",
    );
    for foreign in [
        "cloud.to.user.user_ada.organization.globex.members.update",
        "service.to.quests.organization.globex.realm.editor.catalog.fetch",
        "service.to.quests.organization.globex.realm.editor.collection.read",
        "service.to.quests.organization.globex.realm.editor.formula.complete",
        "service.to.quests.organization.globex.realm.editor.formula.display",
        "service.to.quests.organization.globex.realm.editor.formula.explain",
        "service.to.quests.organization.globex.realm.editor.formula.fix",
        "service.to.quests.organization.globex.realm.editor.formula.types",
        "service.to.quests.organization.globex.realm.editor.content.types",
        "service.to.quests.organization.acme.realm.event.emit.user.user_grace",
        "service.to.quests.organization.acme.realm.view.watch.user.user_grace",
        "service.to.quests.organization.acme.realm.view.changed.user.user_ada",
        "service.to.quests.organization.globex.realm.event.emit.user.user_ada",
        "service.to.quests.organization.globex.realm.view.watch.user.user_ada",
        "service.to.quests.organization.acme.realm.editor.authoring.edit.commit.user.user_grace",
        "service.to.quests.organization.acme.realm.editor.authoring.edit.undo.user.user_grace",
        "service.to.quests.organization.acme.realm.editor.authoring.submission.query.user.user_grace",
        "service.to.quests.organization.acme.realm.editor.authoring.edit.commit.service.engine_one",
        "service.to.quests.organization.acme.realm.evidence.read.user.user_grace",
        "service.from.quests.organization.acme.realm.engine.engine_one.evidence.service.realm_host",
        "typewriter.presence.organization.globex.user.user_ada",
    ] {
        assert!(
            !permits(&permissions.publish, foreign),
            "{foreign} is granted"
        );
    }
    for foreign in [
        "service.from.quests.organization.globex.realm.editor.catalog.invalidate",
        "service.to.quests.organization.acme.realm.view.changed.user.user_grace",
        "service.to.quests.organization.globex.realm.view.changed.user.user_ada",
        "service.to.quests.organization.acme.realm.view.watch.user.user_ada",
    ] {
        assert!(
            !permits(&permissions.subscribe, foreign),
            "{foreign} can be heard"
        );
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn member_starts_cancels_and_follows_only_its_own_presentation_searches(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    seed_organization(context, &acme(), ada(), &[]).await?;

    let permissions = member_grants(context, ada(), &acme()).await?;

    let own = "user.user_ada.editor.presentation.search.first_tab";
    let own_cancel = format!("{own}.cancel");
    let start = realm_route("quests", "acme", own);
    let updates = realm_event("quests", "acme", own);
    assert!(permits(&permissions.publish, &start));
    assert!(permits(
        &permissions.publish,
        &realm_route("quests", "acme", &own_cancel)
    ));
    assert!(permits(&permissions.subscribe, &updates));

    // The last user is a wildcard: one subscription must not follow every member's searches.
    for (organization, user) in [
        ("acme", "user_grace"),
        ("globex", "user_ada"),
        ("acme", "*"),
    ] {
        let foreign = format!("user.{user}.editor.presentation.search.first_tab");
        for route in [foreign.clone(), format!("{foreign}.cancel")] {
            let subject = realm_route("quests", organization, &route);
            assert!(
                !permits(&permissions.publish, &subject),
                "{subject} is granted"
            );
        }
        let subject = realm_event("quests", organization, &foreign);
        assert!(
            !permits(&permissions.subscribe, &subject),
            "{subject} is granted"
        );
    }

    // Only the realm sends updates and reads requests, also for the member's own search.
    assert!(!permits(&permissions.publish, &updates));
    assert!(!permits(&permissions.subscribe, &start));

    // An address without a member would bring every search of the realm to every tab.
    let shared = "editor.presentation.search";
    for route in [shared, "editor.presentation.search.cancel"] {
        assert!(!permits(
            &permissions.publish,
            &realm_route("quests", "acme", route)
        ));
    }
    assert!(!permits(
        &permissions.subscribe,
        &realm_event("quests", "acme", shared)
    ));
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn member_reaches_every_realm_of_its_organization_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    seed_organization(context, &acme(), ada(), &[]).await?;

    let permissions = member_grants(context, ada(), &acme()).await?;

    // A realm created after connect is reachable without a new connection: no realm is enumerated.
    for realm in ["quests", "realm_created_later"] {
        assert!(permits(
            &permissions.publish,
            &format!("service.to.{realm}.organization.acme.realm.editor.catalog.fetch")
        ));
    }
    let realm_grants = permissions
        .publish
        .allow
        .iter()
        .chain(&permissions.subscribe.allow)
        .filter(|subject| subject.starts_with("service."));
    for subject in realm_grants {
        assert!(
            subject.starts_with("service.to.*.organization.acme.realm.")
                || subject.starts_with("service.from.*.organization.acme.realm."),
            "realm grant outside the organization: {subject}"
        );
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn punctuation_in_record_keys_remains_raw_in_generated_grants(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let world = Organization::new("writers-world");
    seed_organization(context, &world, ada(), &[]).await?;

    let grant = request_permissions(
        context,
        PANEL_POLICY,
        &sign_in(ada().token(), "Ada Lovelace", Some(world.id())),
    )
    .await?;

    assert_eq!(grant.tags, ["user:user_ada", "organization:writers-world"]);
    assert!(permits(
        &grant.permissions.publish,
        "service.to.quests.organization.writers-world.realm.editor.catalog.fetch"
    ));
    assert!(
        grant
            .permissions
            .publish
            .allow
            .iter()
            .chain(&grant.permissions.subscribe.allow)
            .all(|subject| !subject.contains('`'))
    );
    Ok(())
}
