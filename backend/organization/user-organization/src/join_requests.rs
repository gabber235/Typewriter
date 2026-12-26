use otel_wasi::ResultWithSlug;
use serde::Deserialize;
use wasmcloud_utils::{
    database::{
        RecordId as DatabaseRecordId, TransactionOutcome, transaction_query, transaction_query_file,
    },
    skir::base::organization::v1::{join_request::*, role::OrganizationRole, user::*},
    skir_domain_result,
    skir_utils::RecordIdKeyIdentity,
    skir_variant,
};

use wasmcloud_utils::database::organization::{
    OrganizationRecord,
    projections::{JoinRequestProjection, OrganizationMemberProjection},
};

/// Transaction outcomes for submitting a join code.
///
/// The successful variants carry the projection values and sequence numbers produced by the
/// same transaction. The handler uses those values to publish the user view, the organization
/// view, and, for a single use code, the code removal without rereading mutable state.
#[derive(Debug, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
enum JoinSubmissionOutcome {
    CodeNotFoundError,
    AlreadyMemberError,
    NoAssignableRolesError,
    MaxPendingRequestsError,
    PendingRequestExistsError,
    RequestMade {
        request: JoinRequestProjection,
        single_use: bool,
        code_id: DatabaseRecordId,
        user_sequence: i64,
        organization_sequence: i64,
        join_codes_sequence: Option<i64>,
    },
    AutoAccepted {
        organization: OrganizationRecord,
        member: OrganizationMemberProjection,
        single_use: bool,
        code_id: DatabaseRecordId,
        user_sequence: i64,
        organization_sequence: i64,
        join_codes_sequence: Option<i64>,
    },
}

/// Database result from deleting a pending request and advancing both request view sequences.
///
/// The request projection is retained so cancellation can publish the organization view after
/// the edge has been deleted.
#[derive(Debug, Deserialize)]
struct CancelledJoinRequest {
    request: JoinRequestProjection,
    user_sequence: i64,
    organization_sequence: i64,
}

/// Returns the user's current unexpired join requests.
///
/// The snapshot carries the sequence owned by the user request projection. Request creation and
/// cancellation publish later changes on that same user stream.
#[tracing::instrument(skip_all)]
pub async fn handle_watch(
    scope: wasmcloud_utils::transport::UserScope,
    _request: WatchUserJoinRequestsRequest,
) -> Result<WatchUserJoinRequestsResponse, otel_wasi::Error> {
    let user_id = scope.user.as_str();
    otel_wasi::main_attribute!("user.id" = user_id.to_string());
    wasmcloud_utils::database::organization::snapshots::user_join_requests(DatabaseRecordId::new(
        "user", user_id,
    ))
    .await
}

/// Submits a join code for the user in the message subject.
///
/// The transaction rejects expired or invalid admission state, then either creates a pending
/// request or creates membership with the code's assignable roles. It also advances every affected
/// projection sequence and atomically consumes a single use code. Successful outcomes publish the
/// resulting user and organization changes after commit and return the user scoped event.
#[tracing::instrument(skip_all)]
pub async fn handle_request(
    scope: wasmcloud_utils::transport::UserScope,
    request: SubmitUserJoinRequestRequest,
) -> Result<SubmitUserJoinRequestResponse, otel_wasi::Error> {
    let user_id = scope.user.as_str();
    otel_wasi::main_attribute!("user.id" = user_id.to_string());
    let user_key = user_id;
    let user_id = DatabaseRecordId::new("user", user_key);
    wasmcloud_utils::validate_record_ids!(
        SubmitUserJoinRequestResponse,
        request.code,
        "organization_join_code"
    );

    let code = request.code;
    let result = submit_join_code(user_id, &code).await?;

    let outcome = skir_domain_result!(SubmitUserJoinRequestResponse, result);
    match outcome {
        JoinSubmissionOutcome::CodeNotFoundError => rejected(
            "code_not_found",
            skir_variant!(SubmitUserJoinRequestResponse::CodeNotFoundError { code }),
        ),
        JoinSubmissionOutcome::AlreadyMemberError => rejected(
            "already_member_error",
            skir_variant!(SubmitUserJoinRequestResponse::AlreadyMemberError),
        ),
        JoinSubmissionOutcome::NoAssignableRolesError => rejected(
            "no_assignable_roles_error",
            skir_variant!(SubmitUserJoinRequestResponse::NoAssignableRolesError),
        ),
        JoinSubmissionOutcome::MaxPendingRequestsError => rejected(
            "max_pending_requests_error",
            skir_variant!(SubmitUserJoinRequestResponse::MaxPendingRequestsError),
        ),
        JoinSubmissionOutcome::PendingRequestExistsError => rejected(
            "pending_request_exists_error",
            skir_variant!(SubmitUserJoinRequestResponse::PendingRequestExistsError),
        ),
        JoinSubmissionOutcome::RequestMade {
            request,
            single_use,
            code_id,
            user_sequence,
            organization_sequence,
            join_codes_sequence,
        } => {
            let organization_id = request.organization.id.key.raw_identity()?;
            let (user_request, user_event) =
                publish_request_made(user_key, &request, user_sequence, organization_sequence)
                    .await?;
            publish_consumed_code(organization_id, single_use, code_id, join_codes_sequence)
                .await?;

            otel_wasi::main_attribute!("join_request.outcome" = "request_made");
            Ok(skir_variant!(SubmitUserJoinRequestResponse::RequestMade {
                request: user_request,
                event: user_event
            }))
        }
        JoinSubmissionOutcome::AutoAccepted {
            organization,
            member,
            single_use,
            code_id,
            user_sequence,
            organization_sequence,
            join_codes_sequence,
        } => {
            let organization_id = organization.id.key.raw_identity()?;
            let roles = member
                .roles
                .iter()
                .cloned()
                .map(OrganizationRole::from)
                .collect();
            let user_event = publish_auto_accepted(
                user_key,
                &organization,
                member,
                user_sequence,
                organization_sequence,
            )
            .await?;
            publish_consumed_code(organization_id, single_use, code_id, join_codes_sequence)
                .await?;

            otel_wasi::main_attribute!("join_request.outcome" = "auto_accepted");
            Ok(skir_variant!(SubmitUserJoinRequestResponse::AutoAccepted {
                member: AutoAcceptedMember {
                    organization_id: organization.id.into(),
                    organization_name: organization.name,
                    organization_logo_url: organization.logo_url,
                    roles,
                    _unrecognized: None,
                },
                event: user_event
            }))
        }
    }
}

/// Runs the join submission transaction for one user and code.
async fn submit_join_code(
    user_id: DatabaseRecordId,
    code: &wasmcloud_utils::skir::base::kernel::v1::record_id::RecordId,
) -> Result<TransactionOutcome<JoinSubmissionOutcome>, otel_wasi::Error> {
    transaction_query_file!(
        JoinSubmissionOutcome,
        "src/join_submission_transaction.surql",
    )
    .bind("user", user_id)
    .bind("code", DatabaseRecordId::from(code))
    .execute()
    .await
    .error_with_slug("join-request-query-failed")?
    .decode()
    .error_with_slug("join-request-result-parse-failed")
}

/// Records why the transaction rejected the submission and returns its domain response.
fn rejected(
    outcome: &'static str,
    response: SubmitUserJoinRequestResponse,
) -> Result<SubmitUserJoinRequestResponse, otel_wasi::Error> {
    otel_wasi::main_attribute!("join_request.outcome" = outcome);
    Ok(response)
}

/// Publishes a new pending request to the user and organization request projections.
///
/// Returns the user scoped request and event that the submitter receives in the response.
async fn publish_request_made(
    user_key: &str,
    request: &JoinRequestProjection,
    user_sequence: i64,
    organization_sequence: i64,
) -> Result<(UserJoinRequest, UserJoinRequestsChanged), otel_wasi::Error> {
    let organization_id = request.organization.id.key.raw_identity()?;
    let user_request: UserJoinRequest = request.clone().into();
    let user_event = UserJoinRequestsChanged {
        sequence: user_sequence,
        changes: vec![UserJoinRequestsChange::Add(Box::new(user_request.clone()))],
        ..Default::default()
    };
    wasmcloud_utils::transport_routes::UserJoinRequestsWatchRoute::delivery(
        &wasmcloud_utils::transport::UserScope::from_tokens(user_key)?,
    )
    .persist(user_event.clone())
    .await?;
    let organization_event = OrganizationJoinRequestsChanged {
        sequence: organization_sequence,
        changes: vec![OrganizationJoinRequestsChange::Add(Box::new(
            request.clone().into(),
        ))],
        ..Default::default()
    };
    wasmcloud_utils::transport_routes::OrganizationJoinRequestsWatchRoute::delivery(
        &wasmcloud_utils::transport::OrganizationScope::from_tokens(organization_id)?,
    )
    .persist(organization_event)
    .await?;
    Ok((user_request, user_event))
}

/// Publishes an automatically accepted membership to the user organization view and the
/// organization member projection.
///
/// Returns the user scoped event that the submitter receives in the response.
async fn publish_auto_accepted(
    user_key: &str,
    organization: &OrganizationRecord,
    member: OrganizationMemberProjection,
    user_sequence: i64,
    organization_sequence: i64,
) -> Result<
    wasmcloud_utils::skir::base::organization::v1::organization::UserOrganizationsChanged,
    otel_wasi::Error,
> {
    let organization_id = organization.id.key.raw_identity()?;
    let organization_value: wasmcloud_utils::skir::base::organization::v1::organization::Organization =
        organization.clone().into();
    let user_event = wasmcloud_utils::skir::base::organization::v1::organization::UserOrganizationsChanged {
        sequence: user_sequence,
        changes: vec![wasmcloud_utils::skir::base::organization::v1::organization::UserOrganizationsChange::Add(Box::new(organization_value))],
        ..Default::default()
    };
    wasmcloud_utils::transport_routes::UserOrganizationsWatchRoute::delivery(
        &wasmcloud_utils::transport::UserScope::from_tokens(user_key)?,
    )
    .persist(user_event.clone())
    .await?;
    let member_value: wasmcloud_utils::skir::base::organization::v1::member::OrganizationMember =
        member.into();
    let member_event = wasmcloud_utils::skir::base::organization::v1::member::OrganizationMembersChanged {
        sequence: organization_sequence,
        changes: vec![wasmcloud_utils::skir::base::organization::v1::member::OrganizationMembersChange::Add(Box::new(member_value))],
        ..Default::default()
    };
    wasmcloud_utils::transport_routes::OrganizationMembersWatchRoute::delivery(
        &wasmcloud_utils::transport::OrganizationScope::from_tokens(organization_id)?,
    )
    .persist(member_event)
    .await?;
    Ok(user_event)
}

/// Persists the removal event for a consumed single use code.
///
/// A sequence is mandatory when the transaction deleted the code. A missing sequence indicates a
/// mismatch between the transaction result and the publication contract, so it fails rather than
/// emitting an unsequenced change.
async fn publish_consumed_code(
    organization_id: &str,
    single_use: bool,
    code_id: DatabaseRecordId,
    sequence: Option<i64>,
) -> Result<(), otel_wasi::Error> {
    if single_use {
        let event = wasmcloud_utils::skir::base::organization::v1::join_codes::OrganizationJoinCodesChanged {
            sequence: sequence.ok_or_else(|| otel_wasi::Error::new(
                "join-code-sequence-missing",
                "single use code mutation omitted its sequence",
            ))?,
            changes: vec![wasmcloud_utils::skir::base::organization::v1::join_codes::OrganizationJoinCodesChange::Remove(Box::new(code_id.into()))],
            ..Default::default()
        };
        wasmcloud_utils::transport_routes::OrganizationJoinCodesWatchRoute::delivery(
            &wasmcloud_utils::transport::OrganizationScope::from_tokens(organization_id)?,
        )
        .persist(event)
        .await?;
    }
    Ok(())
}

/// Cancels one pending request owned by the user in the message subject.
///
/// The transaction deletes the request and advances both the user and organization request
/// sequences. The handler then persists removal changes to both projections. A missing request is
/// returned as a domain result and produces no change event.
#[tracing::instrument(skip_all)]
pub async fn handle_cancel(
    scope: wasmcloud_utils::transport::UserScope,
    request: CancelUserJoinRequestRequest,
) -> Result<CancelUserJoinRequestResponse, otel_wasi::Error> {
    let user_id = scope.user.as_str();
    otel_wasi::main_attribute!("user.id" = user_id.to_string());
    let user_key = user_id;
    let user_id = DatabaseRecordId::new("user", user_id);
    wasmcloud_utils::validate_record_ids!(
        CancelUserJoinRequestResponse,
        request.request_id,
        "request_to_join"
    );

    let request_id = request.request_id;

    let join_request = transaction_query!(
        Option<CancelledJoinRequest>,
        r#"
        BEGIN TRANSACTION;
        RETURN {
            LET $request = SELECT id, in.* as user, out.* as organization, requested_at, expires_at FROM $request
                WHERE in = $user_id;

            IF array::len($request) = 0 { RETURN NONE };
            DELETE $request.id;
            LET $user_sequence = UPDATE ONLY $user_id SET join_requests_sequence += 1
                RETURN VALUE join_requests_sequence;
            LET $organization_sequence = UPDATE ONLY $request[0].organization.id SET join_requests_sequence += 1
                RETURN VALUE join_requests_sequence;

            RETURN {
                request: $request[0],
                user_sequence: $user_sequence,
                organization_sequence: $organization_sequence
            };
        };
        COMMIT TRANSACTION;
        "#,
        )
        .bind(
            "request",
            DatabaseRecordId::from(&request_id),
        )
    .bind("user_id", user_id)
    .execute()
    .await
    .error_with_slug("join-request-cancel-query-failed")?
    .decode()
    .error_with_slug("join-request-cancel-result-parse-failed")?;
    let join_request = skir_domain_result!(CancelUserJoinRequestResponse, join_request);

    let Some(join_request) = join_request else {
        otel_wasi::main_attribute!("join_request.outcome" = "request_not_found");
        return Ok(skir_variant!(
            CancelUserJoinRequestResponse::RequestNotFoundError { request_id }
        ));
    };

    let event = UserJoinRequestsChanged {
        sequence: join_request.user_sequence,
        changes: vec![UserJoinRequestsChange::Remove(Box::new(request_id.clone()))],
        ..Default::default()
    };
    wasmcloud_utils::transport_routes::UserJoinRequestsWatchRoute::delivery(
        &wasmcloud_utils::transport::UserScope::from_tokens(user_key)?,
    )
    .persist(event.clone())
    .await?;

    let organization_event = OrganizationJoinRequestsChanged {
        sequence: join_request.organization_sequence,
        changes: vec![OrganizationJoinRequestsChange::Remove(Box::new(request_id))],
        ..Default::default()
    };
    let organization_id = join_request.request.organization.id.key.raw_identity()?;
    wasmcloud_utils::transport_routes::OrganizationJoinRequestsWatchRoute::delivery(
        &wasmcloud_utils::transport::OrganizationScope::from_tokens(organization_id)?,
    )
    .persist(organization_event)
    .await?;

    otel_wasi::main_attribute!(
        "organization.id" = join_request.request.organization.id.key.to_string(),
        "join_request.outcome" = "cancelled"
    );
    Ok(skir_variant!(CancelUserJoinRequestResponse::Success {
        event
    }))
}
