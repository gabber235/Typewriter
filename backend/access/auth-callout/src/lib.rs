//! NATS authorization callout for Typewriter identities.
//!
//! NATS first sends an authorization request containing the connecting user's NATS key and
//! the presented external JWT. This crate validates the request envelope, validates the external
//! JWT against configured issuer and JWKS trust anchors, and asks
//! `auth-typewriter-permissions` for entity policy. The returned policy is translated into a
//! signed NATS user JWT and sent back to NATS.
//!
//! The sentinel is only the bootstrap identity exposed before a NATS identity exists. It is
//! separate from this callout. The callout trusts neither client supplied identity qualifiers nor
//! external claims until the JWT has passed signature, issuer, audience, and time checks. The
//! permission service owns publish and subscribe policy. Any permission resolution or signing
//! failure fails the callout rather than granting an identity.
//!
//! Requests carry the user's token and responses carry a signed one, and an error message ends in
//! the trace of its request. Spans therefore skip all arguments and name the fields they record,
//! and error messages never quote a token, a key, or content that failed to parse.

wit_bindgen::generate!({
    with: {
        "wasmcloud:nats/jetstream@0.1.0": wasmcloud_utils::wasmcloud::messaging::jetstream,
        "wasmcloud:nats/core@0.1.0": wasmcloud_utils::wasmcloud::messaging::core,
        "wasmcloud:nats/core-handler@0.1.0": wasmcloud_utils::wasmcloud::messaging::core_handler,
    },
    generate_all,
});

use std::collections::HashMap;

use base64::Engine;
use config::IssuerConfig;
use jose::UntypedAdditionalProperties;
use nats_jwt_rs::{
    Claim, Claims,
    authorization::{AuthRequest, AuthResponse, ClientInfo, ConnectOpts, ServerID},
    types::GenericFields,
    user::User,
};
use nkeys::KeyPair;
use otel_wasi::{ResultWithSlug, WithSlug, attribute, main_attribute, wasi_error};
use serde::{Deserialize, Serialize};
use wasmcloud_utils::{
    skir::base::access::v1::permission::{
        EntityPermissionQualifier, GetEntityPermissionRequest, GetEntityPermissionResponse,
    },
    skir_client::UnrecognizedValues::Drop,
    transport::{InternalComponentScope, ReplyPacing, request_route},
    transport_routes::{PanelPermissionResolveRoute, ServicesPermissionResolveRoute},
    wasmcloud::messaging::{core_handler::Guest, reply, types},
};

/// Validated external issuer configuration used at the authentication boundary.
pub mod config;
/// JWT parsing, JWKS retrieval, signature verification, and claim validation.
pub mod jwt;

#[cfg(test)]
mod test_support;

struct AuthCallout;
wasmcloud_utils::export!(AuthCallout);

const EXPECTED_AUDIENCE: &str = "nats-authorization-request";

impl Guest for AuthCallout {
    #[otel_wasi::wasi_instrument(service = "auth-callout", export)]
    async fn handle_message(msg: types::NatsMessage) -> Result<(), otel_wasi::Error> {
        handle_message_async(msg).await
    }
}

async fn handle_message_async(msg: types::NatsMessage) -> Result<(), otel_wasi::Error> {
    // The NATS server waits for one unframed answer, so the reply never waits for credit.
    let pacing = ReplyPacing {
        credit: false,
        received: std::time::Instant::now(),
    };
    main_attribute!(
        "messaging.destination.name" = msg.subject.clone(),
        "messaging.reply_to.present" = msg.reply_to.is_some(),
    );

    let keypair = get_nats_issuer_keypair()?;
    main_attribute!("auth.nats_issuer_keypair.loaded" = true);

    let request = match decode_auth_request(&msg.body) {
        Ok(req) => {
            main_attribute!(
                "auth.request.decode.success" = true,
                "auth.request.user_nkey" = req.payload().user_nkey.clone(),
                "auth.request.server.id" = req.payload().server.id.clone(),
                "auth.request.issuer" = req.iss.clone(),
                "auth.request.connect.user.present" = req.payload().connect_opts.user.is_some(),
                "auth.request.qualifier.present" = req.payload().connect_opts.nkey.is_some(),
            );
            if let Some(audience) = &req.aud {
                main_attribute!("auth.request.audience" = audience.clone());
            }
            req
        }
        Err(e) => {
            main_attribute!("auth.request.decode.success" = false);
            return Err(e);
        }
    };

    let user_nkey = request.payload().user_nkey.clone();
    let server_id = request.payload().server.id.clone();

    let mut response = create_auth_response(user_nkey.clone(), server_id.clone());
    main_attribute!(
        "auth.response.created" = true,
        "auth.response.user_nkey" = user_nkey,
        "auth.response.server.id" = server_id,
    );

    match process_user_jwt(&request).await? {
        Some(jwt) => {
            main_attribute!(
                "auth.outcome" = "authorized",
                "auth.response.jwt.present" = true,
            );
            response.payload_mut().jwt = jwt;
        }
        None => {
            main_attribute!(
                "auth.outcome" = "denied",
                "auth.response.jwt.present" = false,
                "auth.response.error" = "user not authorized",
            );
            response.payload_mut().error = "user not authorized".to_string();
        }
    };

    let data = match response.encode(&keypair) {
        Ok(data) => data,
        Err(e) => {
            main_attribute!("auth.outcome" = "failed");
            return Err(e.with_slug("auth-callout-response-encode-failed"));
        }
    };
    main_attribute!("auth.response.encoded.size" = data.len() as i64);

    if let Err(e) = reply(msg, data, pacing).await {
        main_attribute!("auth.outcome" = "failed");
        return Err(e);
    }
    main_attribute!("auth.reply.sent" = true);
    Ok(())
}

#[tracing::instrument(skip_all)]
fn get_nats_issuer_keypair() -> Result<KeyPair, otel_wasi::Error> {
    let seed = std::env::var("NATS_ISSUER_SEED").map_err(|_| {
        wasi_error!(
            "auth-callout-keypair-load-failed",
            "NATS_ISSUER_SEED not found in environment"
        )
    })?;

    KeyPair::from_seed(&seed).error_with_slug("auth-callout-keypair-load-failed")
}

#[tracing::instrument(skip_all, fields(user_nkey = user_nkey, server_id = server_id))]
fn create_auth_response(user_nkey: String, server_id: String) -> Claims<AuthResponse> {
    let mut response = AuthResponse::generic_claim(user_nkey);
    response.aud = Some(server_id);
    response
}

#[tracing::instrument(skip_all)]
async fn process_user_jwt(
    request: &Claims<AuthRequest>,
) -> Result<Option<String>, otel_wasi::Error> {
    let Some(raw_jwt) = request.payload().connect_opts.pass.clone() else {
        main_attribute!("auth.jwt.present" = false, "auth.outcome" = "denied",);
        return Ok(None);
    };
    main_attribute!("auth.jwt.present" = true,);
    attribute!("auth.jwt.raw.size" = raw_jwt.len() as i64);

    let configs = load_issuer_configs()?;
    main_attribute!("auth.issuer_config.count" = configs.len() as i64);

    let clock = jwt::SystemValidationClock;
    let (jwt, issuer) = match validate_user_jwt(&raw_jwt, &configs, &clock)? {
        Some(result) => {
            main_attribute!(
                "auth.jwt.validation.success" = true,
                "auth.jwt.issuer_config.id" = result.1.id.clone(),
            );
            result
        }
        None => {
            let username = request.payload().connect_opts.user.clone();
            main_attribute!(
                "auth.jwt.validation.success" = false,
                "auth.outcome" = "denied",
                "auth.request.connect.user" = username.unwrap_or_else(|| "Unknown".to_string()),
            );
            return Ok(None);
        }
    };

    let keypair = get_signing_keypair(&issuer.id)?;
    main_attribute!(
        "auth.signing_keypair.loaded" = true,
        "auth.signing_keypair.issuer_id" = issuer.id.clone(),
    );

    let Some(qualifier) = request.payload().connect_opts.nkey.clone() else {
        return Err(wasi_error!(
            "auth-callout-connect-opts-nkey-required",
            "connect_opts.nkey is required, missing entity permission qualifier"
        ));
    };

    let qualifier = base64::engine::general_purpose::STANDARD
        .decode(&qualifier)
        .error_with_slug("auth-callout-connect-opts-nkey-invalid")?;

    let qualifier = EntityPermissionQualifier::serializer()
        .from_bytes(&qualifier, Drop)
        .map_err(|_| {
            wasi_error!(
                "auth-callout-connect-opts-nkey-invalid",
                "connect_opts.nkey does not hold an entity permission qualifier"
            )
        })?;

    let claims = create_user_claims(&jwt, &request.payload().user_nkey, issuer, qualifier).await?;
    main_attribute!("auth.user_claims.created" = true);

    let encoded = claims
        .encode(&keypair)
        .error_with_slug("auth-callout-user-claims-failed")?;
    main_attribute!("auth.response.jwt.size" = encoded.len() as i64);

    Ok(Some(encoded))
}

#[tracing::instrument(skip_all)]
fn load_issuer_configs() -> Result<Vec<IssuerConfig>, otel_wasi::Error> {
    let config_str = std::env::var("ISSUERS").map_err(|_| {
        wasi_error!(
            "auth-callout-issuer-config-load-failed",
            "ISSUERS not found in environment",
        )
    })?;

    let configs = config::parse_issuer_configs(&config_str).map_err(|error| {
        wasi_error!(
            "auth-callout-issuer-config-load-failed",
            "invalid ISSUERS configuration: {}",
            error
        )
    })?;

    attribute!("auth.issuer_config.count" = configs.len() as i64);
    main_attribute!("auth.issuer_config.count" = configs.len() as i64);
    Ok(configs)
}

#[tracing::instrument(skip_all)]
fn validate_user_jwt<'a>(
    raw_jwt: &str,
    configs: &'a [IssuerConfig],
    clock: &impl jwt::ValidationClock,
) -> Result<
    Option<(
        jose::jwt::Claims<UntypedAdditionalProperties>,
        &'a IssuerConfig,
    )>,
    otel_wasi::Error,
> {
    attribute!(
        "auth.jwt.raw.size" = raw_jwt.len() as i64,
        "auth.jwt.issuer_config.candidate.count" = configs.len() as i64,
    );
    jwt::validate_jwt(raw_jwt, configs, clock)
}

#[tracing::instrument(skip_all, fields(issuer_id = issuer_id))]
fn get_signing_keypair(issuer_id: &str) -> Result<KeyPair, otel_wasi::Error> {
    let signing_keys_json = std::env::var("NATS_SIGNING_KEYS").map_err(|_| {
        wasi_error!(
            "auth-callout-signing-keypair-failed",
            "NATS_SIGNING_KEYS not found in environment"
        )
    })?;

    let signing_keys = parse_signing_keys(&signing_keys_json)?;
    attribute!("auth.signing_keypair.config.count" = signing_keys.len() as i64);

    let seed = signing_keys.get(issuer_id).ok_or_else(|| {
        wasi_error!(
            "auth-callout-signing-keypair-failed",
            "No seed found for issuer {}",
            issuer_id
        )
    })?;

    KeyPair::from_seed(seed).error_with_slug("auth-callout-signing-keypair-failed")
}

/// The signing seed of each issuer, by issuer id.
fn parse_signing_keys(json: &str) -> Result<HashMap<String, String>, otel_wasi::Error> {
    serde_json::from_str(json).map_err(|error| {
        wasi_error!(
            "auth-callout-signing-keypair-failed",
            "invalid NATS_SIGNING_KEYS: {}",
            json_failure(&error)
        )
    })
}

/// Where and how JSON failed to parse, without the value `serde_json` quotes in its own message.
fn json_failure(error: &serde_json::Error) -> String {
    format!(
        "{:?} error at line {} column {}",
        error.classify(),
        error.line(),
        error.column()
    )
}

#[tracing::instrument(skip_all, fields(user_nkey = user_nkey, issuer_id = issuer.id))]
async fn create_user_claims(
    jwt: &jose::jwt::Claims<UntypedAdditionalProperties>,
    user_nkey: &str,
    issuer: &IssuerConfig,
    qualifier: EntityPermissionQualifier,
) -> Result<Claims<User>, otel_wasi::Error> {
    let name = jwt
        .additional
        .get("name")
        .and_then(|value| value.as_str())
        .unwrap_or("Unknown")
        .to_string();

    let mut claims = User::new_claims(name, user_nkey.to_string());
    claims.payload_mut().issuer_account = Some(issuer.nats_account_key.clone());
    main_attribute!(
        "auth.user_claims.user_nkey" = user_nkey.to_string(),
        "auth.user_claims.issuer.id" = issuer.id.clone(),
    );

    match &qualifier {
        EntityPermissionQualifier::Unknown(_) => {
            main_attribute!("auth.user_claims.qualifier.type" = "unknown");
        }
        EntityPermissionQualifier::User(organization_id) => {
            main_attribute!("auth.user_claims.qualifier.type" = "user");
            if let Some(organization_id) = &organization_id.organization_id {
                main_attribute!("auth.user_claims.qualifier.organization_id" = organization_id);
            }
        }
        EntityPermissionQualifier::Service(_) => {
            main_attribute!("auth.user_claims.qualifier.type" = "service");
        }
    }

    // A resolver failure is an authorization failure, never an empty grant.
    let response = match request_permissions(jwt, issuer.id.as_str(), qualifier).await? {
        GetEntityPermissionResponse::Granted(grant) => *grant,
        GetEntityPermissionResponse::InternalError(_) | GetEntityPermissionResponse::Unknown(_) => {
            return Err(wasi_error!(
                "auth-permissions-unavailable",
                "Permission resolution failed"
            ));
        }
    };
    main_attribute!(
        "auth.permissions.tags.count" = response.tags.len() as i64,
        "auth.permissions.publish.allow.count" = response.permissions.publish.allow.len() as i64,
        "auth.permissions.publish.deny.count" = response.permissions.publish.deny.len() as i64,
        "auth.permissions.subscribe.allow.count" =
            response.permissions.subscribe.allow.len() as i64,
        "auth.permissions.subscribe.deny.count" = response.permissions.subscribe.deny.len() as i64,
    );

    if let Some(max_messages) = response
        .permissions
        .response
        .as_ref()
        .and_then(|r| r.max_messages)
    {
        main_attribute!("auth.permissions.response.max_messages" = max_messages as i64);
    }

    if let Some(ttl) = response
        .permissions
        .response
        .as_ref()
        .and_then(|r| r.ttl.clone())
    {
        main_attribute!("auth.permissions.response.ttl_ms" = ttl.milliseconds);
    }

    let nats_permissions = nats_permissions::convert_permissions(response.permissions);
    claims.payload_mut().permissions.permissions = nats_permissions;
    main_attribute!("auth.permissions.converted" = true);

    if !response.tags.is_empty() {
        main_attribute!("auth.permissions.tags.attached" = true);
        claims.payload_mut().generic_fields.tags = Some(response.tags);
    }

    Ok(claims)
}

#[tracing::instrument(skip_all, fields(issuer_id = issuer_id))]
async fn request_permissions(
    jwt: &jose::jwt::Claims<UntypedAdditionalProperties>,
    issuer_id: &str,
    qualifier: EntityPermissionQualifier,
) -> Result<GetEntityPermissionResponse, otel_wasi::Error> {
    let jwt_bytes =
        serde_json::to_vec(jwt).error_with_slug("auth-callout-permissions-request-failed")?;
    attribute!("auth.permissions.request.jwt_claims.size" = jwt_bytes.len() as i64);

    let request = GetEntityPermissionRequest {
        qualifier,
        jwt_claims: jwt_bytes,
        ..Default::default()
    };

    let scope = InternalComponentScope;
    let permission_response = match issuer_id {
        "typewriter-panel" => {
            request_route::<PanelPermissionResolveRoute>(&scope, &request).await?
        }
        "typewriter-services" => {
            request_route::<ServicesPermissionResolveRoute>(&scope, &request).await?
        }
        _ => {
            return Err(wasi_error!(
                "auth-callout-permissions-issuer-unsupported",
                "Issuer has no permission route"
            ));
        }
    };
    main_attribute!("auth.permissions.response.decode.success" = true);

    Ok(permission_response)
}

fn decode_auth_request(body: &[u8]) -> Result<Claims<AuthRequest>, otel_wasi::Error> {
    if !body.starts_with(b"eyJ0") {
        main_attribute!("auth.request.decode.success" = false);
        return Err(wasi_error!(
            "auth-callout-request-decode-failed",
            "encryption mismatch: payload is encrypted"
        ));
    }

    let jwt = std::str::from_utf8(body).error_with_slug("auth-callout-request-decode-failed")?;
    attribute!("auth.request.jwt.size" = jwt.len() as i64);

    let claims: Claims<FixedAuthRequest> = Claims::decode(jwt).map_err(|error| {
        let reason = error.downcast_ref::<serde_json::Error>().map_or_else(
            || "invalid header, encoding, or signature".to_string(),
            json_failure,
        );
        wasi_error!("auth-callout-request-decode-failed", "{}", reason)
    })?;
    let claims: Claims<AuthRequest> = Claims {
        aud: claims.aud,
        exp: claims.exp,
        iat: claims.iat,
        id: claims.id,
        iss: claims.iss,
        jti: claims.jti,
        name: claims.name,
        nats: claims.nats.into(),
        nbf: claims.nbf,
        sub: claims.sub,
    };

    validate_auth_request_claims(&claims)?;
    main_attribute!("auth.request.decode.success" = true);

    Ok(claims)
}

#[derive(Debug, Serialize, Deserialize, Default, Clone)]
/// Optional TLS shape retained alongside the authorization request adapter.
///
/// The active [`FixedAuthRequest`] does not include this type. Its conversion supplies no TLS
/// data to the NATS claim, so certificate fields do not participate in the callout's decision.
pub struct FixedClientTLS {
    version: String,
    cipher: String,
    certs: Option<Vec<String>>,
    verified_chains: Option<Vec<Vec<String>>>,
}

/// Decodable form of the NATS authorization request.
///
/// Omits TLS details from decoding and sets `client_tls` to `None` when converting to the library
/// claim. The callout validates the request issuer, server identity, and required audience before
/// using the external credentials carried in its connection options.
#[derive(Debug, Serialize, Deserialize, Clone)]
#[serde(rename_all = "snake_case")]
pub struct FixedAuthRequest {
    #[serde(rename = "server_id")]
    pub server: ServerID,
    pub user_nkey: String,
    pub client_info: ClientInfo,
    pub connect_opts: ConnectOpts,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub request_nonce: Option<String>,

    #[serde(flatten)]
    pub generic_fields: GenericFields,
}

impl Claim for FixedAuthRequest {
    fn validate() {}
}

impl From<FixedAuthRequest> for AuthRequest {
    fn from(value: FixedAuthRequest) -> Self {
        AuthRequest {
            server: value.server,
            user_nkey: value.user_nkey,
            client_info: value.client_info,
            connect_opts: value.connect_opts,
            client_tls: None,
            request_nonce: value.request_nonce,
            generic_fields: value.generic_fields,
        }
    }
}

fn validate_auth_request_claims(claims: &Claims<AuthRequest>) -> Result<(), otel_wasi::Error> {
    if !claims.iss.starts_with('N') {
        main_attribute!("auth.request.claims.valid" = false,);
        return Err(wasi_error!(
            "auth-callout-request-claims-validate-failed",
            "expected server: {}",
            claims.iss,
        ));
    }

    if claims.iss != claims.payload().server.id {
        main_attribute!("auth.request.claims.valid" = false,);
        return Err(wasi_error!(
            "auth-callout-request-claims-validate-failed",
            "issuers don't match: {} != {}",
            claims.iss,
            claims.payload().server.id,
        ));
    }

    let Some(audience) = &claims.aud else {
        main_attribute!("auth.request.claims.valid" = false,);
        return Err(wasi_error!(
            "auth-callout-request-claims-validate-failed",
            "missing audience",
        ));
    };

    if *audience != *EXPECTED_AUDIENCE {
        main_attribute!(
            "auth.request.claims.valid" = false,
            "auth.request.audience" = audience.clone(),
        );
        return Err(wasi_error!(
            "auth-callout-request-claims-validate-failed",
            "unexpected audience: {} (expected: {})",
            audience,
            EXPECTED_AUDIENCE,
        ));
    }

    main_attribute!(
        "auth.request.claims.valid" = true,
        "auth.request.audience" = audience.clone(),
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use base64::engine::general_purpose::URL_SAFE_NO_PAD;
    use otel_wasi::WasiError;

    use super::*;

    const SECRET: &str = "recognizable-secret";

    #[test]
    fn an_undecodable_request_fails_without_quoting_it() {
        let _main_span = otel_wasi::enter_main_span(tracing::Span::none());
        let header = serde_json::json!({ "typ": "JWT", "alg": "ed25519-nkey" });
        let claims = serde_json::json!({
            "iss": "issuer",
            "iat": 0,
            "jti": "",
            "sub": "",
            "nats": { "connect_opts": SECRET, "server_id": SECRET }
        });
        let request = [header, claims]
            .map(|part| URL_SAFE_NO_PAD.encode(part.to_string()))
            .join(".")
            + ".signature";

        let error = decode_auth_request(request.as_bytes()).expect_err("the request is malformed");

        assert_eq!(error.slug(), "auth-callout-request-decode-failed");
        assert!(
            error.message().starts_with("Data error at line 1"),
            "{}",
            error.message()
        );
        assert!(!error.message().contains(SECRET), "{}", error.message());
    }

    #[test]
    fn unreadable_signing_keys_fail_without_quoting_them() {
        let json = serde_json::json!(SECRET).to_string();

        let error = parse_signing_keys(&json).expect_err("a bare seed is no map of seeds");

        assert_eq!(error.slug(), "auth-callout-signing-keypair-failed");
        assert!(
            error.message().contains("Data error at line 1"),
            "{}",
            error.message()
        );
        assert!(!error.message().contains(SECRET), "{}", error.message());
    }
}
