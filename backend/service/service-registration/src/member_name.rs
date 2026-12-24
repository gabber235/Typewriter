//! What a service may call a member of its organization.

use otel_wasi::ResultWithSlug;
use wasmcloud_utils::{
    database::{RecordId, read_query},
    skir::base::service::v1::topology::{
        GetMemberNameRequest, GetMemberNameResponse, GetMemberNameResponse_Found,
        GetMemberNameResponse_NotFoundError,
    },
    skir_variant,
    transport::ServiceScope,
};

/// Returns the name of a member of the organization the calling service belongs to.
///
/// The organization comes from the authenticated service subject and never from the request. A user
/// outside it, a member without a name and an unbound service all give `NotFound`, so the answer
/// does not tell whether a user exists.
#[tracing::instrument(skip_all)]
pub async fn handle(
    scope: ServiceScope,
    request: GetMemberNameRequest,
) -> Result<GetMemberNameResponse, otel_wasi::Error> {
    wasmcloud_utils::validate_record_ids!(GetMemberNameResponse, request.user_id, "user");
    let name: Option<String> = read_query!(
        r#"
        LET $organization = array::first(SELECT VALUE organization FROM $service_id);

        RETURN IF $organization = NONE {
            NONE
        } ELSE {
            array::first(
                SELECT VALUE in.name FROM member_of WHERE in = $user_id AND out = $organization
            )
        };
        "#,
    )
    .bind(
        "service_id",
        RecordId::new("service", scope.service.as_str()),
    )
    .bind("user_id", RecordId::from(&request.user_id))
    .execute()
    .await
    .error_with_slug("member-name-query-failed")?
    .parse()
    .error_with_slug("member-name-decode-failed")?;

    Ok(match name {
        Some(name) => skir_variant!(GetMemberNameResponse::Found { name }),
        None => skir_variant!(GetMemberNameResponse::NotFoundError {}),
    })
}
