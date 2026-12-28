//! What only the founder of an organization can do: change it, transfer it and delete it.
//!
//! The database functions check that the actor is the founder in the transaction that writes, so
//! somebody who handed the organization over a moment ago changes nothing. Every command tells the
//! organization list of each member after the commit, which is where every open page reads the
//! organization from.

use otel_wasi::ResultWithSlug;
use serde::Deserialize;
use wasmcloud_utils::{
    database::{
        RecordId, TransactionOutcome,
        organization::{OrganizationRecord, projections::OrganizationMemberProjection},
        transaction_query,
    },
    publication::{
        CapturedOnly, CommittedChange, MembershipFact, PublicationEffect, PublicationExecutor,
    },
    skir::base::organization::v1::{join_request::*, member::*, organization::*},
    skir_domain_result,
    skir_utils::RecordIdKeyIdentity,
    skir_variant,
    transport::OrganizationActorScope,
};

/// The organization list of one member, and the sequence of the change it must be told.
#[derive(Debug, Deserialize)]
struct ChangedList {
    user: RecordId,
    sequence: i64,
}

/// A request to join that ended with the organization.
#[derive(Debug, Deserialize)]
struct EndedRequest {
    user: RecordId,
    request: RecordId,
    sequence: i64,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "outcome", rename_all = "kebab-case")]
enum OrganizationUpdateOutcome {
    Updated {
        organization: OrganizationRecord,
        lists: Vec<ChangedList>,
    },
    ConflictError {
        actual: OrganizationRecord,
    },
}

#[derive(Debug, Deserialize)]
struct TransferredOrganization {
    organization: OrganizationRecord,
    lists: Vec<ChangedList>,
    members: Vec<OrganizationMemberProjection>,
    members_sequence: i64,
}

#[derive(Debug, Deserialize)]
struct DeletedOrganization {
    lists: Vec<ChangedList>,
    requests: Vec<EndedRequest>,
}

/// Tells every list the same `change`. Returns the event of `actor` for the reply as well.
fn tell_lists(
    lists: Vec<ChangedList>,
    actor: &RecordId,
    change: &UserOrganizationsChange,
) -> Result<(UserOrganizationsChanged, Vec<PublicationEffect>), otel_wasi::Error> {
    let mut own = UserOrganizationsChanged::default();
    let mut effects = Vec::with_capacity(lists.len());
    for list in lists {
        let event = UserOrganizationsChanged {
            sequence: list.sequence,
            changes: vec![change.clone()],
            ..Default::default()
        };
        if list.user == *actor {
            own = event.clone();
        }
        effects.push(PublicationEffect::CapturedMembership(
            MembershipFact::UserOrganizations {
                user: list.user.key.raw_identity()?.to_owned(),
                event,
            },
        ));
    }
    Ok((own, effects))
}

async fn publish<R>(reply: R, effects: Vec<PublicationEffect>) -> Result<R, otel_wasi::Error> {
    CommittedChange::new(reply, effects)
        .publish_with(&PublicationExecutor {
            refresher: CapturedOnly,
        })
        .await
}

/// Changes the name and the logo of the organization.
///
/// The expected revision makes concurrent changes explicit. Success tells every member. A stale
/// request that already landed answers with the stored organization and tells the actor again.
#[tracing::instrument(skip_all)]
pub async fn handle_update(
    scope: OrganizationActorScope,
    request: UpdateOrganizationRequest,
) -> Result<UpdateOrganizationResponse, otel_wasi::Error> {
    let (actor, organization) = addressed(&scope);
    let result = transaction_query!(
        OrganizationUpdateOutcome,
        r#"
        BEGIN TRANSACTION;

        // An absent logo binds as NULL, which `option<string>` rejects.
        RETURN fn::organization::update($org, $actor, $expected_revision, $name, $logo_url ?? NONE);

        COMMIT TRANSACTION;
        "#,
    )
    .bind("org", organization)
    .bind("actor", actor.clone())
    .bind("expected_revision", request.expected_revision)
    .bind("name", request.name)
    .bind("logo_url", request.logo_url)
    .execute()
    .await
    .error_with_slug("organization-update-query-failed")?
    .decode()
    .error_with_slug("organization-update-result-parse-failed")?;

    // The contract nests these two, so they are answered before the others.
    if let TransactionOutcome::Rejected(error) = &result {
        let invalid = match error.message() {
            "name-invalid-error" => Some(OrganizationUpdateValidationError::NameInvalid),
            "logo-url-invalid-error" => Some(OrganizationUpdateValidationError::LogoUrlInvalid),
            _ => None,
        };
        if let Some(invalid) = invalid {
            otel_wasi::main_attribute!("organization.outcome" = "invalid");
            return Ok(UpdateOrganizationResponse::ValidationError(Box::new(
                invalid,
            )));
        }
    }

    match skir_domain_result!(UpdateOrganizationResponse, result) {
        OrganizationUpdateOutcome::ConflictError { actual } => {
            otel_wasi::main_attribute!("organization.outcome" = "conflict");
            Ok(skir_variant!(UpdateOrganizationResponse::ConflictError {
                expected_revision: request.expected_revision,
                actual: actual.into(),
            }))
        }
        OrganizationUpdateOutcome::Updated {
            organization,
            lists,
        } => {
            otel_wasi::main_attribute!("organization.outcome" = "updated");
            let organization: Organization = organization.into();
            let change = UserOrganizationsChange::Update(Box::new(organization.clone()));
            let (event, effects) = tell_lists(lists, &actor, &change)?;
            publish(
                skir_variant!(UpdateOrganizationResponse::Success {
                    organization,
                    event,
                }),
                effects,
            )
            .await
        }
    }
}

/// Makes another member the founder.
///
/// One transaction moves the founder and the founder role, so there always is exactly one founder
/// who is a member. Success tells every member who the founder is, and the roles of both.
#[tracing::instrument(skip_all)]
pub async fn handle_transfer(
    scope: OrganizationActorScope,
    request: TransferOrganizationRequest,
) -> Result<TransferOrganizationResponse, otel_wasi::Error> {
    wasmcloud_utils::validate_record_ids!(TransferOrganizationResponse, request.user_id, "user");
    let (actor, organization) = addressed(&scope);
    let result = transaction_query!(
        TransferredOrganization,
        r#"
        BEGIN TRANSACTION;

        RETURN fn::organization::transfer($org, $actor, $next);

        COMMIT TRANSACTION;
        "#,
    )
    .bind("org", organization)
    .bind("actor", actor.clone())
    .bind("next", RecordId::from(&request.user_id))
    .execute()
    .await
    .error_with_slug("organization-transfer-query-failed")?
    .decode()
    .error_with_slug("organization-transfer-result-parse-failed")?;
    let transferred = skir_domain_result!(TransferOrganizationResponse, result,
        "user-not-member-error" => { user_id: request.user_id.clone() }
    );
    otel_wasi::main_attribute!("organization.outcome" = "transferred");

    let organization: Organization = transferred.organization.into();
    let change = UserOrganizationsChange::Update(Box::new(organization.clone()));
    let (event, mut effects) = tell_lists(transferred.lists, &actor, &change)?;
    let members_event = OrganizationMembersChanged {
        sequence: transferred.members_sequence,
        changes: transferred
            .members
            .into_iter()
            .map(|member| OrganizationMembersChange::Update(Box::new(member.into())))
            .collect(),
        ..Default::default()
    };
    effects.push(PublicationEffect::CapturedMembership(
        MembershipFact::Members {
            organization: scope.organization.as_str().to_owned(),
            event: members_event.clone(),
        },
    ));
    publish(
        skir_variant!(TransferOrganizationResponse::Success {
            organization,
            event,
            members_event,
        }),
        effects,
    )
    .await
}

/// Deletes the organization for everybody in it.
///
/// Its services stay and can be connected to another organization, as after unbinding them one by
/// one. Success tells every member, and everyone whose request to join ended with it.
#[tracing::instrument(skip_all)]
pub async fn handle_delete(
    scope: OrganizationActorScope,
    _request: DeleteOrganizationRequest,
) -> Result<DeleteOrganizationResponse, otel_wasi::Error> {
    let (actor, organization) = addressed(&scope);
    let result = transaction_query!(
        DeletedOrganization,
        r#"
        BEGIN TRANSACTION;

        RETURN fn::organization::delete($org, $actor);

        COMMIT TRANSACTION;
        "#,
    )
    .bind("org", organization.clone())
    .bind("actor", actor.clone())
    .execute()
    .await
    .error_with_slug("organization-delete-query-failed")?
    .decode()
    .error_with_slug("organization-delete-result-parse-failed")?;
    let deleted = skir_domain_result!(DeleteOrganizationResponse, result);
    otel_wasi::main_attribute!("organization.outcome" = "deleted");

    let change = UserOrganizationsChange::Remove(Box::new(organization.into()));
    let (event, mut effects) = tell_lists(deleted.lists, &actor, &change)?;
    for ended in deleted.requests {
        effects.push(PublicationEffect::CapturedMembership(
            MembershipFact::UserJoinRequests {
                user: ended.user.key.raw_identity()?.to_owned(),
                event: UserJoinRequestsChanged {
                    sequence: ended.sequence,
                    changes: vec![UserJoinRequestsChange::Remove(Box::new(
                        ended.request.into(),
                    ))],
                    ..Default::default()
                },
            },
        ));
    }
    publish(
        skir_variant!(DeleteOrganizationResponse::Success { event }),
        effects,
    )
    .await
}

/// The person who acts, and the organization they act on.
fn addressed(scope: &OrganizationActorScope) -> (RecordId, RecordId) {
    let actor = scope.user.as_str();
    let organization = scope.organization.as_str();
    otel_wasi::main_attribute!(
        "actor.id" = actor.to_string(),
        "organization.id" = organization.to_string()
    );
    (
        RecordId::new("user", actor),
        RecordId::new("organization", organization),
    )
}
