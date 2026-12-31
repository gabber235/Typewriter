//! Service grants, checked by the subjects a service must and must not reach.

use super::AuthTypewriterPermissions;
use typewriter_component_test::{
    access::{
        Realm, SERVICE_POLICY, bound_service, expect_binding, expect_bound, expect_scope, permits,
        request_permissions, service_grants, service_sign_in,
    },
    prelude::*,
};
use wasmcloud_utils::{
    skir::base::{
        access::v1::permission::GetEntityPermissionResponse,
        service::v1::{
            status::{
                QueryServiceBindingResponse, QueryServiceBindingResponse_Binding, ServiceBinding,
            },
            topology::GetServiceMessagingScopeResponse,
        },
    },
    skir_variant,
    transport_routes::{REPLY_TTL_MS, SERVICE_RESPONSE_LIMIT},
};

/// Another realm of Acme and the same realm key in another organization.
const FOREIGN: [(&str, &str); 2] = [("foreign_realm", "acme"), ("quests", "globex")];

#[component_test(AuthTypewriterPermissions)]
async fn a_service_may_answer_every_frame_of_its_largest_reply(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;

    let response = permissions
        .response
        .ok_or_else(|| anyhow::anyhow!("a service needs a response permission"))?;
    assert_eq!(
        response.max_messages,
        SERVICE_RESPONSE_LIMIT.map(|limit| limit as i32)
    );
    assert_eq!(
        response.ttl.as_ref().map(|ttl| ttl.milliseconds),
        Some(REPLY_TTL_MS)
    );
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn a_service_login_records_which_service_but_not_its_groups(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    service_grants(context, "engine_one", Realm::Attached("quests")).await?;

    context
        .wait_for_span("handle-message", std::time::Duration::from_secs(2))
        .await?;
    let telemetry = context.recorded_telemetry()?;
    assert!(telemetry.contains("auth.entity.id=engine_one"));
    assert!(telemetry.contains("auth.entity.name=Fixture Service"));
    assert!(!telemetry.contains("fixture-service-group"));
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn a_service_listens_at_any_depth_below_its_own_reply_inbox_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;
    let own = permissions
        .subscribe
        .allow
        .iter()
        .find_map(|subject| subject.strip_suffix(".>"))
        .filter(|prefix| prefix.starts_with("_INBOX."))
        .ok_or_else(|| anyhow::anyhow!("the service has no reply inbox at any depth"))?
        .to_owned();

    // A JetStream client listens one token below a reply inbox of its own.
    assert!(permits(&permissions.subscribe, &format!("{own}.reply")));
    assert!(permits(&permissions.subscribe, &format!("{own}.request.*")));
    assert!(!permits(
        &permissions.subscribe,
        "_INBOX.another_service.request.*"
    ));
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn an_attached_engine_reads_published_content_of_its_realm_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;

    assert!(permits(
        &permissions.publish,
        &realm_route("quests", "acme", "editor.authoring.compiled.query")
    ));
    assert!(permits(
        &permissions.subscribe,
        &realm_event("quests", "acme", "editor.authoring.compiled.changed")
    ));
    for route in [
        "shared.catalog.fetch",
        "shared.blob.fetch",
        "shared.publish",
    ] {
        assert!(permits(
            &permissions.publish,
            &realm_route("quests", "acme", route)
        ));
    }
    // Publishing and serving authoring belong to the realm host, never to an attached engine.
    assert!(!permits(
        &permissions.subscribe,
        &realm_route("quests", "acme", "editor.authoring.state.query")
    ));
    for route in [
        "editor.authoring.edit.commit",
        "editor.authoring.publish",
        "editor.collection.read",
        "editor.formula.complete",
        "editor.formula.display",
        "editor.formula.explain",
        "editor.formula.fix",
        "editor.formula.types",
        "editor.content.types",
        "user.user_ada.editor.presentation.search.first_tab",
        "user.user_ada.editor.presentation.search.first_tab.cancel",
    ] {
        assert!(!permits(
            &permissions.publish,
            &realm_route("quests", "acme", route)
        ));
        assert!(!permits(
            &permissions.subscribe,
            &realm_route("quests", "acme", route)
        ));
    }
    let search_updates = realm_event(
        "quests",
        "acme",
        "user.user_ada.editor.presentation.search.first_tab",
    );
    assert!(!permits(&permissions.publish, &search_updates));
    assert!(!permits(&permissions.subscribe, &search_updates));
    for (realm, organization) in FOREIGN {
        assert!(!permits(
            &permissions.publish,
            &realm_route(realm, organization, "editor.authoring.compiled.query")
        ));
        assert!(!permits(
            &permissions.subscribe,
            &realm_event(realm, organization, "editor.authoring.compiled.changed")
        ));
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn an_attached_engine_saves_edits_of_its_realm_under_its_own_name_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    for (service, other) in [("engine_one", "engine_two"), ("engine_two", "engine_one")] {
        let permissions = service_grants(context, service, Realm::Attached("quests")).await?;

        for route in [
            "editor.authoring.state.query",
            "editor.authoring.history.query",
        ] {
            assert!(permits(
                &permissions.publish,
                &realm_route("quests", "acme", route)
            ));
        }
        assert!(permits(
            &permissions.subscribe,
            &realm_event("quests", "acme", "editor.authoring.changed")
        ));
        for route in [
            "editor.authoring.edit.commit",
            "editor.authoring.edit.undo",
            "editor.authoring.submission.query",
        ] {
            let own = format!("{route}.service.{service}");
            assert!(permits(
                &permissions.publish,
                &realm_route("quests", "acme", &own)
            ));
            for foreign in [
                format!("{route}.service.{other}"),
                format!("{route}.user.user_ada"),
                format!("{route}.user.{service}"),
            ] {
                assert!(
                    !permits(
                        &permissions.publish,
                        &realm_route("quests", "acme", &foreign)
                    ),
                    "{service} may call {foreign}"
                );
            }
            for (realm, organization) in FOREIGN {
                assert!(!permits(
                    &permissions.publish,
                    &realm_route(realm, organization, &own)
                ));
            }
        }
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn an_attached_engine_answers_the_panes_of_its_realm_but_cannot_act_as_a_user(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;

    for route in ["event.emit.user.user_ada", "view.watch.user.user_ada"] {
        assert!(permits(
            &permissions.subscribe,
            &realm_route("quests", "acme", route)
        ));
        assert!(!permits(
            &permissions.publish,
            &realm_route("quests", "acme", route)
        ));
        for (realm, organization) in FOREIGN {
            assert!(!permits(
                &permissions.subscribe,
                &realm_route(realm, organization, route)
            ));
        }
    }
    let update = "view.changed.user.user_ada";
    assert!(permits(
        &permissions.publish,
        &realm_route("quests", "acme", update)
    ));
    for (realm, organization) in FOREIGN {
        assert!(!permits(
            &permissions.publish,
            &realm_route(realm, organization, update)
        ));
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn only_a_realm_host_asks_an_engine_for_evidence_and_only_under_its_own_name(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let host = service_grants(context, "realm_host", Realm::Owned("quests")).await?;
    let engine = service_grants(context, "engine_one", Realm::Attached("quests")).await?;
    let evidence = |service: &str| format!("engine.engine_one.evidence.service.{service}");

    assert!(permits(
        &host.publish,
        &realm_event("quests", "acme", &evidence("realm_host"))
    ));
    assert!(!permits(
        &host.publish,
        &realm_event("quests", "acme", &evidence("engine_one"))
    ));
    for (realm, organization) in FOREIGN {
        assert!(!permits(
            &host.publish,
            &realm_event(realm, organization, &evidence("realm_host"))
        ));
    }

    // The engine hears its host, which is another service, and may ask nobody itself.
    assert!(permits(
        &engine.subscribe,
        &realm_event("quests", "acme", &evidence("realm_host"))
    ));
    for service in ["engine_one", "realm_host"] {
        for subject in [
            realm_event("quests", "acme", &evidence(service)),
            realm_route("quests", "acme", &evidence(service)),
        ] {
            assert!(
                !permits(&engine.publish, &subject),
                "an attached engine may publish {subject}"
            );
        }
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn an_attached_engine_follows_rollout_but_cannot_lead_it(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;

    for step in ["probe", "command", "status"] {
        let own = realm_event("quests", "acme", &format!("rollout.{step}"));
        assert!(permits(&permissions.subscribe, &own));
        assert!(!permits(&permissions.publish, &own));
        for (realm, organization) in FOREIGN {
            let foreign = realm_event(realm, organization, &format!("rollout.{step}"));
            assert!(!permits(&permissions.subscribe, &foreign));
            assert!(!permits(&permissions.publish, &foreign));
        }
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn an_attached_engine_keeps_sessions_in_its_own_realms_bucket_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;

    for subject in [
        "$JS.API.STREAM.INFO.KV_sessions_quests",
        "$JS.API.DIRECT.GET.KV_sessions_quests.$KV.sessions_quests.minecraft.player.player",
        "$JS.API.CONSUMER.CREATE.KV_sessions_quests.listing.$KV.sessions_quests.minecraft.player.*",
        "$KV.sessions_quests.minecraft.player.player",
    ] {
        assert!(
            permits(&permissions.publish, subject),
            "the engine cannot reach {subject}"
        );
    }
    // Only the realm host creates the bucket, and no engine reaches another realm's.
    assert!(!permits(
        &permissions.publish,
        "$JS.API.STREAM.CREATE.KV_sessions_quests"
    ));
    assert!(!permits(&permissions.publish, "$JS.API.INFO"));
    for subject in [
        "$JS.API.STREAM.INFO.KV_sessions_foreign_realm",
        "$KV.sessions_foreign_realm.minecraft.player.player",
    ] {
        assert!(
            !permits(&permissions.publish, subject),
            "the engine reaches {subject}"
        );
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn an_attached_engine_observes_every_engine_of_its_realm_and_answers_only_as_itself(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;
    let row =
        |realm: &str, service: &str| format!("$KV.observations_{realm}.mirror.a.b.{service}.run");

    assert!(permits(&permissions.publish, &row("quests", "engine_one")));
    assert!(permits(
        &permissions.publish,
        &format!(
            "$JS.API.DIRECT.GET.KV_observations_quests.{}",
            row("quests", "engine_two")
        )
    ));
    for foreign in [
        row("quests", "engine_two"),
        row("foreign_realm", "engine_one"),
    ] {
        assert!(
            !permits(&permissions.publish, &foreign),
            "the engine writes {foreign}"
        );
    }

    let observe = |service: &str| {
        realm_route(
            "quests",
            "acme",
            &format!("engine.paper.observe.service.{service}"),
        )
    };
    assert!(permits(&permissions.publish, &observe("engine_one")));
    assert!(!permits(&permissions.publish, &observe("engine_two")));
    for sender in ["engine_one", "engine_two"] {
        assert!(
            permits(&permissions.subscribe, &observe(sender)),
            "the engine does not hear {sender}"
        );
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn an_attached_engine_receives_the_panel_presence_of_its_organization_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "engine_one", Realm::Attached("quests")).await?;

    assert!(permits(
        &permissions.subscribe,
        "typewriter.presence.organization.acme.user.*"
    ));
    assert!(!permits(
        &permissions.subscribe,
        "typewriter.presence.organization.globex.user.*"
    ));
    assert!(!permits(
        &permissions.publish,
        "typewriter.presence.organization.acme.user.user_ada"
    ));
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn a_realm_host_creates_the_buckets_of_its_realms_engines_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "realm_host", Realm::Owned("quests")).await?;

    assert!(permits(
        &permissions.publish,
        "$JS.API.STREAM.CREATE.KV_sessions_quests"
    ));
    assert!(permits(
        &permissions.publish,
        "$JS.API.STREAM.CREATE.KV_observations_quests"
    ));
    // The host may run an engine too, but owning the bucket lets it answer for no other service.
    assert!(!permits(
        &permissions.publish,
        "$KV.observations_quests.mirror.a.b.engine_one.run"
    ));
    // The key value client reads the account's JetStream info before it creates a bucket.
    assert!(permits(&permissions.publish, "$JS.API.INFO"));
    assert!(!permits(
        &permissions.publish,
        "$JS.API.STREAM.CREATE.KV_sessions_foreign_realm"
    ));
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn a_bound_service_reports_its_lifecycle_on_its_own_subjects(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    bound_service(context, "engine_one", Realm::Attached("quests"))?;

    let grant =
        request_permissions(context, SERVICE_POLICY, &service_sign_in("engine_one")).await?;

    assert_eq!(grant.tags, ["service:engine_one", "organization:acme"]);
    let permissions = &grant.permissions;
    for subject in [
        "cloud.to.service.engine_one.heartbeat",
        "cloud.to.service.engine_one.shutdown",
        "cloud.to.service.engine_one.execution.watch",
        "cloud.to.service.engine_one.execution.register",
        "cloud.to.service.engine_one.execution.report",
    ] {
        assert!(
            permits(&permissions.publish, subject),
            "{subject} is not granted"
        );
        assert!(!permits(
            &permissions.publish,
            &subject.replace("engine_one", "engine_two")
        ));
    }
    assert!(permits(
        &permissions.subscribe,
        "cloud.from.service.engine_one.registration.bound"
    ));
    assert!(!permits(
        &permissions.subscribe,
        "cloud.from.service.engine_two.registration.bound"
    ));
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn a_realm_host_serves_its_realm_routes_only(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "realm_host", Realm::Owned("quests")).await?;

    for route in [
        "editor.catalog.fetch",
        "editor.collection.read",
        "editor.formula.complete",
        "editor.formula.display",
        "editor.formula.explain",
        "editor.formula.fix",
        "editor.formula.types",
        "editor.content.types",
        "user.user_ada.editor.presentation.search.first_tab",
        "user.user_ada.editor.presentation.search.first_tab.cancel",
        "user.user_grace.editor.presentation.search.first_tab",
        "editor.authoring.state.query",
        "editor.authoring.history.query",
        "editor.authoring.edit.commit.user.user_ada",
        "editor.authoring.edit.commit.service.engine_one",
        "editor.authoring.edit.undo.user.user_ada",
        "editor.authoring.edit.undo.service.engine_one",
        "editor.authoring.submission.query.user.user_ada",
        "editor.authoring.submission.query.service.engine_one",
        "editor.authoring.publish",
        "editor.authoring.compiled.query",
        "shared.blob.store",
        "shared.publish",
    ] {
        assert!(
            permits(
                &permissions.subscribe,
                &realm_route("quests", "acme", route)
            ),
            "the host cannot serve {route}"
        );
        for (realm, organization) in FOREIGN {
            assert!(!permits(
                &permissions.subscribe,
                &realm_route(realm, organization, route)
            ));
        }
    }
    for event in [
        "editor.catalog.invalidate",
        "user.user_ada.editor.presentation.search.first_tab",
        "user.user_grace.editor.presentation.search.first_tab",
        "editor.authoring.changed",
        "editor.authoring.compiled.changed",
    ] {
        assert!(permits(
            &permissions.publish,
            &realm_event("quests", "acme", event)
        ));
        for (realm, organization) in FOREIGN {
            assert!(!permits(
                &permissions.publish,
                &realm_event(realm, organization, event)
            ));
        }
    }
    // Search updates name the member that asked, so none can go to the whole realm at once.
    assert!(!permits(
        &permissions.publish,
        &realm_event("quests", "acme", "editor.presentation.search")
    ));
    // Bulk reads reply on the requester inbox under the response permission, not on a subject.
    assert!(!permits(
        &permissions.publish,
        &realm_event("quests", "acme", "editor.catalog.fetch.transfer")
    ));
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn a_realm_host_coordinates_rollout_of_its_realm(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "realm_host", Realm::Owned("quests")).await?;

    for step in ["probe", "command", "status"] {
        assert!(permits(
            &permissions.publish,
            &realm_event("quests", "acme", &format!("rollout.{step}"))
        ));
        for (realm, organization) in FOREIGN {
            assert!(!permits(
                &permissions.publish,
                &realm_event(realm, organization, &format!("rollout.{step}"))
            ));
        }
    }
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn failed_scope_lookup_replies_internal_error_instead_of_a_grant(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    expect_bound(context, "failing_host")?;
    expect_scope(
        context,
        "failing_host",
        GetServiceMessagingScopeResponse::InternalError(Box::default()),
    )?;

    // The callout receives a typed failure at once instead of waiting for a reply.
    let reply: GetEntityPermissionResponse = context
        .request(SERVICE_POLICY, &service_sign_in("failing_host"))
        .await?;

    assert!(
        matches!(reply, GetEntityPermissionResponse::InternalError(_)),
        "{reply:?}"
    );
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn unknown_service_gets_no_permissions(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    expect_binding(
        context,
        "stranger",
        QueryServiceBindingResponse::ServiceNotFoundError(Box::default()),
    )?;

    let reply: GetEntityPermissionResponse = context
        .request(SERVICE_POLICY, &service_sign_in("stranger"))
        .await?;

    assert!(
        matches!(reply, GetEntityPermissionResponse::InternalError(_)),
        "{reply:?}"
    );
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn unassigned_bound_service_receives_no_realm_permissions(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    let permissions = service_grants(context, "idle_host", Realm::None).await?;

    assert!(
        permissions
            .publish
            .allow
            .iter()
            .chain(&permissions.subscribe.allow)
            .all(|subject| !subject.contains(".realm."))
    );
    Ok(())
}

#[component_test(AuthTypewriterPermissions)]
async fn unbound_service_receives_registration_notification_permission(
    context: &mut TestContext<AuthTypewriterPermissions>,
) -> TestResult {
    expect_binding(
        context,
        "engine_one",
        skir_variant!(QueryServiceBindingResponse::Binding {
            binding: ServiceBinding::Unbound,
        }),
    )?;

    let grant =
        request_permissions(context, SERVICE_POLICY, &service_sign_in("engine_one")).await?;

    assert_eq!(grant.tags, ["service:engine_one"]);
    assert!(permits(
        &grant.permissions.subscribe,
        "cloud.from.service.engine_one.registration.bound"
    ));
    assert!(grant.permissions.publish.allow.iter().all(|subject| {
        !subject.contains(".organization.") && !subject.starts_with("service.from.")
    }));
    Ok(())
}
