//! Stores uploaded pictures, and lets go of those no organization uses.

use otel_wasi::{Error, ResultWithSlug};
use sha2::{Digest, Sha256};
use wasmcloud_utils::{
    database::{RecordId, TransactionOutcome, transaction_query},
    skir::base::organization::v1::organization::*,
    skir_domain_result,
    skir_utils::RecordIdKeyIdentity,
    skir_variant,
    transport::UserScope,
};

use crate::{
    bucket::Bucket,
    picture::{Written, write_anew},
};

/// Answers that own pictures are stored here.
pub async fn handle_check(
    _scope: UserScope,
    _request: CheckOrganizationPicturesRequest,
) -> Result<CheckOrganizationPicturesResponse, Error> {
    Ok(skir_variant!(CheckOrganizationPicturesResponse::Success {}))
}

/// Writes the picture anew, stores it and answers with its address.
///
/// Anybody may found an organization, so anybody who is signed in may store a picture, up to a
/// number a day. Its record is there before its files, so a picture that was only half stored is
/// let go of like any other nobody uses, and storing it again completes it.
#[tracing::instrument(skip_all)]
pub async fn handle_store(
    scope: UserScope,
    request: StoreOrganizationPictureRequest,
) -> Result<StoreOrganizationPictureResponse, Error> {
    otel_wasi::main_attribute!(
        "user.id" = scope.user.as_str().to_string(),
        "picture.bytes" = request.png.len() as i64
    );
    let Some(written) = write_anew(&request.png).error_with_slug("picture-encode-failed")? else {
        otel_wasi::main_attribute!("picture.outcome" = "invalid");
        return Ok(skir_variant!(
            StoreOrganizationPictureResponse::PictureInvalidError {}
        ));
    };

    let bucket = Bucket::open().await?;
    let key = key_of(&written);
    let address = bucket.address_of(&key);
    let claimed = transaction_query!(
        bool,
        r#"
        BEGIN TRANSACTION;

        RETURN fn::organization::picture::claim($picture, $user, $address);

        COMMIT TRANSACTION;
        "#,
    )
    .bind(
        "picture",
        RecordId::new("organization_picture", key.as_str()),
    )
    .bind("user", RecordId::new("user", scope.user.as_str()))
    .bind("address", &address)
    .execute()
    .await
    .error_with_slug("picture-claim-query-failed")?
    .decode()
    .error_with_slug("picture-claim-result-parse-failed")?;
    skir_domain_result!(StoreOrganizationPictureResponse, claimed);

    bucket.write(&key, written).await?;
    otel_wasi::main_attribute!("picture.outcome" = "stored");

    // The picture is stored whatever happens here. What stays is tried again with the next one.
    if let Err(error) = sweep(&bucket).await {
        tracing::warn!(error = ?error, "unused pictures were not deleted");
    }
    Ok(skir_variant!(StoreOrganizationPictureResponse::Success {
        logo_url: address
    }))
}

/// The hash of what is stored, so the same picture always has the same address.
fn key_of(written: &Written) -> String {
    let hash = Sha256::new()
        .chain_update(&written.large)
        .chain_update(&written.small)
        .finalize();
    hash.iter().map(|byte| format!("{byte:02x}")).collect()
}

/// Deletes a few pictures no organization used for a week.
///
/// They are marked first, so no organization can take one of them, and their records go last, so
/// files that could not be deleted are found again.
#[tracing::instrument(skip_all)]
async fn sweep(bucket: &Bucket) -> Result<(), Error> {
    let leaving = transaction_query!(
        Vec<RecordId>,
        r#"
        BEGIN TRANSACTION;

        RETURN fn::organization::picture::sweep();

        COMMIT TRANSACTION;
        "#,
    )
    .execute()
    .await
    .error_with_slug("picture-sweep-query-failed")?
    .decode()
    .error_with_slug("picture-sweep-result-parse-failed")?;
    let leaving = committed(leaving, "picture-sweep-rejected")?;
    if leaving.is_empty() {
        return Ok(());
    }

    let keys = leaving
        .iter()
        .map(|picture| picture.key.raw_identity())
        .collect::<Result<Vec<_>, _>>()?;
    bucket.delete(&keys).await?;
    let forgotten = transaction_query!(
        bool,
        r#"
        BEGIN TRANSACTION;

        DELETE organization_picture WHERE id IN $leaving AND leaving_at != NONE;
        RETURN true;

        COMMIT TRANSACTION;
        "#,
    )
    .bind("leaving", leaving)
    .execute()
    .await
    .error_with_slug("picture-forget-query-failed")?
    .decode()
    .error_with_slug("picture-forget-result-parse-failed")?;
    committed(forgotten, "picture-forget-rejected").map(drop)
}

/// The value of a transaction that has no reason to be rejected.
fn committed<T>(outcome: TransactionOutcome<T>, slug: &'static str) -> Result<T, Error> {
    match outcome {
        TransactionOutcome::Committed(value) => Ok(value),
        TransactionOutcome::Rejected(error) => Err(Error::new(slug, error.message().to_owned())),
    }
}
