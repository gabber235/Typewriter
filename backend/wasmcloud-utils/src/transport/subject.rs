//! Validated subject tokens and the route scopes rebuilt from them.
//!
//! A scope holds the identities a route subject captures. Component dispatchers rebuild it from
//! the tokens of a received subject, and outbound routes render their subject from it.

use otel_wasi::Error;

/// One identity token of a NATS subject, such as a user, organization, realm or service id.
///
/// A token is never empty and never contains whitespace, the `.` separator, the `*` and `>`
/// wildcards or template braces, so placing it in a subject cannot widen or split that subject.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct SubjectToken(String);

impl SubjectToken {
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl std::str::FromStr for SubjectToken {
    type Err = Error;

    /// Fails with `transport-invalid-token` when the value cannot be one subject token.
    fn from_str(value: &str) -> Result<Self, Self::Err> {
        if value.is_empty()
            || value
                .chars()
                .any(|character| character.is_whitespace() || ".*>{}".contains(character))
        {
            return Err(Error::new(
                "transport-invalid-token",
                "Invalid subject identity",
            ));
        }
        Ok(Self(value.to_owned()))
    }
}

impl std::fmt::Display for SubjectToken {
    fn fmt(&self, output: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        output.write_str(self.as_str())
    }
}

/// The organization and realm of a realm route.
#[derive(Clone, Debug)]
pub struct RealmScope {
    pub organization: SubjectToken,
    pub realm: SubjectToken,
}

impl RealmScope {
    /// Rebuilds the scope from the captured subject tokens.
    pub fn from_tokens(organization: &str, realm: &str) -> Result<Self, Error> {
        Ok(Self {
            organization: organization.parse()?,
            realm: realm.parse()?,
        })
    }
}

/// The service calling a realm route, within the realm it takes part in.
#[derive(Clone, Debug)]
pub struct RealmServiceScope {
    pub organization: SubjectToken,
    pub realm: SubjectToken,
    pub service: SubjectToken,
}

impl RealmServiceScope {
    /// Rebuilds the scope from the captured subject tokens.
    pub fn from_tokens(organization: &str, realm: &str, service: &str) -> Result<Self, Error> {
        Ok(Self {
            organization: organization.parse()?,
            realm: realm.parse()?,
            service: service.parse()?,
        })
    }
}

/// The registered service of a service route.
#[derive(Clone, Debug)]
pub struct ServiceScope {
    pub service: SubjectToken,
}

impl ServiceScope {
    /// Rebuilds the scope from the captured subject token.
    pub fn from_tokens(service: &str) -> Result<Self, Error> {
        Ok(Self {
            service: service.parse()?,
        })
    }
}

/// The acting user within one organization, for routes a member calls about that organization.
#[derive(Clone, Debug)]
pub struct OrganizationActorScope {
    pub user: SubjectToken,
    pub organization: SubjectToken,
}

impl OrganizationActorScope {
    /// Rebuilds the scope from the captured subject tokens.
    pub fn from_tokens(user: &str, organization: &str) -> Result<Self, Error> {
        Ok(Self {
            user: user.parse()?,
            organization: organization.parse()?,
        })
    }
}

/// One organization, for updates every member of that organization receives.
#[derive(Clone, Debug)]
pub struct OrganizationScope {
    pub organization: SubjectToken,
}

impl OrganizationScope {
    /// Rebuilds the scope from the captured subject token.
    pub fn from_tokens(organization: &str) -> Result<Self, Error> {
        Ok(Self {
            organization: organization.parse()?,
        })
    }
}

/// One authenticated user, for routes about that user's own state.
#[derive(Clone, Debug)]
pub struct UserScope {
    pub user: SubjectToken,
}

impl UserScope {
    /// Rebuilds the scope from the captured subject token.
    pub fn from_tokens(user: &str) -> Result<Self, Error> {
        Ok(Self {
            user: user.parse()?,
        })
    }
}

/// The scope of a route between two backend components, whose subject captures no identity.
#[derive(Clone, Copy, Debug)]
pub struct InternalComponentScope;

impl InternalComponentScope {
    /// Builds the scope; it has no tokens to validate.
    pub fn from_tokens() -> Result<Self, Error> {
        Ok(Self)
    }
}

#[cfg(test)]
mod tests {
    use otel_wasi::WasiError as _;
    use proptest::prelude::*;
    use proptest::test_runner::{Config, RngSeed};

    use super::*;
    use crate::transport::test_support::identifier;
    use crate::transport::{OutboundEventRoute, OutboundRequestRoute};
    use crate::transport_routes::{ServiceBindingQueryRoute, UserOrganizationsWatchRoute};

    #[test]
    fn subject_tokens_reject_separators_wildcards_and_whitespace() {
        assert_eq!(
            "writers".parse::<SubjectToken>().unwrap().as_str(),
            "writers"
        );
        for invalid in ["", "a.b", "*", ">", "a b", "{user}", "tab\t"] {
            let error = invalid.parse::<SubjectToken>().unwrap_err();
            assert_eq!(error.slug(), "transport-invalid-token", "{invalid:?}");
        }
    }

    #[test]
    fn scopes_rebuild_from_tokens_in_field_order() {
        let actor = OrganizationActorScope::from_tokens("ada", "writers").unwrap();
        assert_eq!(
            (actor.user.as_str(), actor.organization.as_str()),
            ("ada", "writers")
        );
        let realm = RealmScope::from_tokens("writers", "quests").unwrap();
        assert_eq!(
            (realm.organization.as_str(), realm.realm.as_str()),
            ("writers", "quests")
        );
        assert_eq!(
            ServiceScope::from_tokens("s1").unwrap().service.as_str(),
            "s1"
        );
        assert!(UserScope::from_tokens("a.b").is_err());
        assert!(OrganizationActorScope::from_tokens("ada", "*").is_err());
        assert!(InternalComponentScope::from_tokens().is_ok());
    }

    proptest! {
        #![proptest_config(Config {
            cases: 512,
            rng_seed: RngSeed::Fixed(20_261_027),
            failure_persistence: None,
            ..Config::default()
        })]

        #[test]
        fn an_accepted_identifier_round_trips_and_stays_one_subject_segment(id in identifier()) {
            let Ok(token) = id.parse::<SubjectToken>() else {
                let escapes = id.is_empty()
                    || id.chars().any(|character| {
                        character.is_whitespace() || ".*>{}".contains(character)
                    });
                prop_assert!(escapes, "{id:?} is refused without escaping its segment");
                return Ok(());
            };
            prop_assert_eq!(token.as_str(), id.as_str());
            prop_assert_eq!(token.to_string(), id.clone());

            let service = ServiceScope::from_tokens(&id).expect("an accepted token is a scope");
            let subject = <ServiceBindingQueryRoute as OutboundRequestRoute>::subject(&service);
            prop_assert_eq!(
                subject.split('.').collect::<Vec<_>>(),
                vec!["service", id.as_str(), "binding", "query"]
            );
            prop_assert!(!subject.chars().any(char::is_whitespace), "{subject:?}");
            let parsed = ServiceScope::from_tokens(subject.split('.').nth(1).unwrap_or_default())
                .expect("the segment parses back");
            prop_assert_eq!(parsed.service, service.service);

            let user = UserScope::from_tokens(&id).expect("an accepted token is a scope");
            let subject = <UserOrganizationsWatchRoute as OutboundEventRoute>::subject(&user);
            let segments: Vec<&str> = subject.split('.').collect();
            prop_assert_eq!(
                segments.clone(),
                vec!["typewriter", "to", "user", id.as_str(), "organizations", "changed"]
            );
            prop_assert!(segments.iter().all(|segment| !matches!(*segment, "*" | ">")));
        }
    }
}
