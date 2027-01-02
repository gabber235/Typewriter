/// Authoring state and boundary adapters for one realm's authored content.
///
/// This library connects an [AuthoringScope] to its authoritative catalog,
/// authoring projections, editor resources, capability invocation, and
/// presentation search. Riverpod providers construct the graph only when an
/// organization and an online realm exist. NATS adapters translate between
/// those application contracts and the realm service wire protocols.
///
/// [AuthoringSession] pairs confirmed observations with their checked catalog.
/// [RealmEditing] adapts commands into the [EditingWorkspace] retained by the
/// application local work driver. That workspace owns working values, grouped
/// operations, and save lifecycle across Realm views. The Realm service remains
/// authoritative for durable content.
library;

export "authored_capability_transport.dart";
export "authored_graph_linking.dart";
export "authored_local_rules.dart";
export "authored_ownership.dart";
export "authored_presentation_host.dart";
export "authored_resource_commands.dart";
export "authoring_annotations.dart";
export "authoring_placement.dart";
export "authoring_relation_index.dart";
export "authoring_selectable_resource.dart";
export "authoring_selection_operations.dart";
export "authoring_session.dart";
export "book_uses.dart";
export "chain_links.dart";
export "chosen_player.dart";
export "configuration_use.dart";
export "delete_links_operation.dart";
export "deletion_losses.dart";
export "engine_events.dart";
export "engine_view.dart";
export "engine_view_state.dart";
export "field_fills.dart";
export "kept_places.dart";
export "kinds_before.dart";
export "link_inputs.dart";
export "link_writes.dart";
export "nats_realm_editor_catalog_source.dart";
export "nats_realm_presentation_search_transport.dart";
export "nats_realm_publication_source.dart";
export "nats_resource_operation_transport.dart";
export "online_players.dart";
export "operation_input_draft.dart";
export "outline_landing.dart";
export "override_target.dart";
export "page_xray.dart";
export "player_follow.dart";
export "player_xray.dart";
export "portable_link_choices.dart";
export "prepared_ahead.dart";
export "put_on_link.dart";
export "put_on_link_operation.dart";
export "realm_collection_reader.dart";
export "realm_content_types.dart";
export "realm_edit_model.dart";
export "realm_edit_persistence.dart";
export "realm_editing.dart";
export "realm_editing_binding.dart";
export "realm_editing_registration.dart";
export "realm_formulas.dart";
export "realm_habits.dart";
export "realm_operation_candidates.dart";
export "realm_projected_rows.dart";
export "realm_publication.dart";
export "realm_publication_view.dart";
export "realm_routes.dart";
export "realm_surface_navigation.dart";
export "realm_undo.dart";
export "recent_players.dart";
export "record_difference.dart";
export "replay_position.dart";
export "resource_appearance_provider.dart";
export "resource_creation.dart";
export "resource_drop.dart";
export "resource_issues.dart";
export "resource_operation_runner.dart";
export "resource_operations.dart";
export "resource_outline.dart";
export "resource_settling.dart";
export "surface_navigator.dart";
export "surface_sketch.dart";
export "surround_operation.dart";
export "text_difference.dart";
export "viewed_uses.dart";
export "writing_in_place.dart";
export "xray_replay.dart";
export "xray_said.dart";
