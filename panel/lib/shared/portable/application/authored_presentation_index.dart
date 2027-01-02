import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "authored_presentation_index.freezed.dart";

@freezed
sealed class AuthoredBindingRoot with _$AuthoredBindingRoot {
  const factory AuthoredBindingRoot.resource(skir.ResourceId resource) =
      AuthoredResourceRoot;
  const factory AuthoredBindingRoot.local(
    skir.ExpressionBindingId binding, {
    String? origin,
  }) = AuthoredLocalRoot;
  const factory AuthoredBindingRoot.collection(String sourceId) =
      AuthoredCollectionRoot;
}

@freezed
sealed class AuthoredPathStep with _$AuthoredPathStep {
  const factory AuthoredPathStep.exact(skir.PathSegment segment) =
      ExactAuthoredPathStep;
  const factory AuthoredPathStep.item() = AnyAuthoredItem;
}

/// Identifies an authored record independently of lexical binding aliases.
/// Collection templates reserve fields of their item records, while explicit
/// item paths retain the selected item identity.
@freezed
abstract class AuthoredBindingAddress with _$AuthoredBindingAddress {
  const factory AuthoredBindingAddress({
    required AuthoredBindingRoot root,
    required List<AuthoredPathStep> path,
  }) = _AuthoredBindingAddress;
  const AuthoredBindingAddress._();

  factory AuthoredBindingAddress.binding(
    skir.ExpressionBindingId id,
    PortableExpressionBinding binding,
  ) => AuthoredBindingAddress.at(id, binding.location);

  /// The address of the binding [id] of the value saved at [location].
  factory AuthoredBindingAddress.at(
    skir.ExpressionBindingId id,
    skir.ValueLocation? location,
  ) {
    return AuthoredBindingAddress(
      root: location == null
          ? AuthoredBindingRoot.local(id)
          : AuthoredBindingRoot.resource(location.resource),
      path: [
        for (final segment
            in location?.path.segments ?? const <skir.PathSegment>[])
          AuthoredPathStep.exact(segment),
      ],
    );
  }

  AuthoredBindingAddress append(Iterable<skir.PathSegment> segments) =>
      copyWith(
        path: [
          ...path,
          for (final segment in segments) AuthoredPathStep.exact(segment),
        ],
      );

  AuthoredBindingAddress get items =>
      copyWith(path: [...path, const AuthoredPathStep.item()]);

  /// Matches a concrete record against structural collection item addresses.
  bool matches(AuthoredBindingAddress actual) =>
      root == actual.root &&
      path.length == actual.path.length &&
      _matchesPrefix(actual);

  bool _matchesPrefix(AuthoredBindingAddress actual) {
    if (root != actual.root || path.length > actual.path.length) return false;
    for (var i = 0; i < path.length; i++) {
      final expected = path[i];
      final value = actual.path[i];
      if (expected is AnyAuthoredItem) {
        if (value is! AnyAuthoredItem &&
            (value is! ExactAuthoredPathStep ||
                value.segment is! skir.PathSegment_itemWrapper)) {
          return false;
        }
      } else if (value is AnyAuthoredItem) {
        if (expected is! ExactAuthoredPathStep ||
            expected.segment is! skir.PathSegment_itemWrapper) {
          return false;
        }
      } else if (expected != value) {
        return false;
      }
    }
    return true;
  }

  /// Projects any descendant editor to the first field below its record owner.
  String? fieldBelow(AuthoredBindingAddress record) {
    if (!record._matchesPrefix(this) || path.length <= record.path.length) {
      return null;
    }
    return switch (path[record.path.length]) {
      ExactAuthoredPathStep(
        segment: skir.PathSegment_fieldWrapper(:final value),
      ) =>
        value.name,
      _ => null,
    };
  }
}

extension AuthoredBindingAliases
    on Map<skir.ExpressionBindingId, AuthoredBindingAddress> {
  AuthoredBindingAddress? resolve(skir.BindingRef reference) =>
      this[reference.bindingId]?.append(reference.path.segments);
}

@freezed
abstract class AuthoredBindingUse with _$AuthoredBindingUse {
  const factory AuthoredBindingUse({required AuthoredBindingAddress address}) =
      _AuthoredBindingUse;
}

extension MaterialCollectionSources on skir.PresentationMaterial {
  /// The collections this presentation publishes, by source id.
  Map<String, skir.PresentationCollectionDefinition> get collectionSources => {
    for (final source in dependencies.collections) source.sourceId: source,
  };
}

/// An immutable structural observation of one authored layout application.
/// Conditional visibility does not release an authored field to remainingFields.
@freezed
abstract class AuthoredPresentationIndex with _$AuthoredPresentationIndex {
  const factory AuthoredPresentationIndex({
    required List<AuthoredBindingUse> uses,
  }) = _AuthoredPresentationIndex;
  const AuthoredPresentationIndex._();

  /// Observes controls in their lexical scopes, including hidden decorations.
  /// [onEditableBinding] also receives unresolved and implicit edit destinations.
  /// Excluding the root prefix preserves every descendant prefix and header.
  factory AuthoredPresentationIndex.build(
    skir.PresentationNode layout,
    Map<skir.ExpressionBindingId, AuthoredBindingAddress> aliases, {
    Map<String, skir.PresentationCollectionDefinition> sources = const {},
    bool includeRootPrefix = true,
    void Function(skir.BindingRef, AuthoredBindingAddress?)? onEditableBinding,
    bool Function(
      skir.PresentationNode node,
      skir.PresentationPartElement part,
      Map<skir.ExpressionBindingId, AuthoredBindingAddress> aliases,
    )?
    onPart,
  }) => AuthoredPresentationIndex(
    uses: [
      ..._BindingUseWalk(
        sources,
        onEditableBinding,
        onPart,
      ).walk(layout, aliases, includeRootPrefix),
    ],
  );
}

extension AuthoredPresentationBindings on skir.PresentationNode {
  Iterable<AuthoredBindingUse> authoredBindingUses(
    Map<skir.ExpressionBindingId, AuthoredBindingAddress> aliases,
  ) => _BindingUseWalk(const {}, null, null).walk(this, aliases);
}

final class _BindingUseWalk {
  _BindingUseWalk(this.sources, this.onEditableBinding, this.onPart);

  final Map<String, skir.PresentationCollectionDefinition> sources;
  final void Function(skir.BindingRef, AuthoredBindingAddress?)?
  onEditableBinding;
  final bool Function(
    skir.PresentationNode node,
    skir.PresentationPartElement part,
    Map<skir.ExpressionBindingId, AuthoredBindingAddress> aliases,
  )?
  onPart;

  Iterable<AuthoredBindingUse> walk(
    skir.PresentationNode node,
    Map<skir.ExpressionBindingId, AuthoredBindingAddress> aliases, [
    bool includeRootPrefix = true,
  ]) sync* {
    final control = node.boundControl;
    if (control != null) {
      onEditableBinding?.call(
        control.binding,
        aliases.resolve(control.binding),
      );
      if (aliases.resolve(control.binding) case final address?) {
        yield AuthoredBindingUse(address: address);
      }
    }
    final configured = configuredValueBindingId;
    for (final item in node.header?.items ?? const <skir.HeaderItem>[]) {
      if (item case skir.HeaderItem_reorderHandleWrapper(:final value)) {
        onEditableBinding?.call(value.source, aliases.resolve(value.source));
      }
    }
    switch (node.element) {
      case skir.PresentationElement_partWrapper(:final value):
        if (onPart?.call(node, value, aliases) ?? true) {
          if (value.body case final body?) {
            yield* walk(body, aliases);
          }
        }
      case skir.PresentationElement_remainingFieldsWrapper():
        final reference = skir.BindingRef(
          bindingId: configured,
          path: skir.ValuePath.defaultInstance,
        );
        onEditableBinding?.call(reference, aliases.resolve(reference));
      case skir.PresentationElement_invocationWrapper(:final value):
        final arguments = {...aliases};
        for (final argument in value.arguments) {
          final address = arguments.resolve(argument.binding);
          onEditableBinding?.call(argument.binding, address);
          arguments.remove(argument.input);
          if (address != null) arguments[argument.input] = address;
        }
        final implicit = skir.BindingRef(
          bindingId: configured,
          path: skir.ValuePath.defaultInstance,
        );
        onEditableBinding?.call(implicit, arguments.resolve(implicit));

      case skir.PresentationElement_typedFieldWrapper(:final value):
        if (aliases.resolve(value.binding) case final address?) {
          yield AuthoredBindingUse(address: address);
        }
        if (value.presentation case final child?) {
          yield* walk(child, aliases);
        }
      case skir.PresentationElement_scopedBindingWrapper(:final value):
        final address = aliases.resolve(value.binding);
        final nested = {...aliases}..remove(value.scopeBinding.id);
        if (address != null) nested[value.scopeBinding.id] = address;
        yield* walk(value.child, nested);
      case skir.PresentationElement_recordInputWrapper(:final value):
        if (value.fieldPresentation case final child?) {
          yield* walk(child, aliases);
        }
      case skir.PresentationElement_namedInputWrapper(:final value):
        if (value.payloadPresentation case final child?) {
          yield* walk(child, aliases);
        }
      case skir.PresentationElement_nullableInputWrapper(:final value):
        if (value.valuePresentation case final child?) {
          yield* walk(child, aliases);
        }
      case skir.PresentationElement_searchInputWrapper(:final value):
        AuthoredBindingAddress local(skir.ExpressionBindingId binding) =>
            AuthoredBindingAddress(
              root: AuthoredBindingRoot.local(binding, origin: node.nodeId),
              path: const [],
            );
        if (value.summary case final child?) {
          yield* walk(child, {
            ...aliases,
            value.summaryBinding.id: local(value.summaryBinding.id),
          });
        }
        for (final child in [value.empty, value.loading]) {
          if (child != null) {
            yield* walk(child, aliases);
          }
        }
        yield* _search(value.provider, {
          ...aliases,
          value.queryBinding.id: local(value.queryBinding.id),
        }, node.nodeId);
      case skir.PresentationElement_polymorphicInputWrapper(:final value):
        if (aliases.resolve(value.control.binding) case final address?) {
          for (final option in value.concreteTypes) {
            if (option.presentation case final child?) {
              yield* walk(child, {...aliases, configured: address});
            }
          }
        }
      case skir.PresentationElement_polymorphicMatchWrapper(:final value):
        final address = aliases.resolve(value.binding);
        final nested = {...aliases}..remove(value.scopeBinding.id);
        if (address != null) nested[value.scopeBinding.id] = address;
        for (final item in value.cases) {
          yield* walk(item.child, nested);
        }
        if (value.fallback case final child?) {
          yield* walk(child, aliases);
        }
      case skir.PresentationElement_listInputWrapper(:final value):
        if (value.itemPresentation case final child?) {
          final address =
              aliases.resolve(value.control.binding)?.items ??
              AuthoredBindingAddress(
                root: AuthoredBindingRoot.local(value.itemBinding.id),
                path: const [],
              );
          yield* walk(child, {...aliases, value.itemBinding.id: address});
        }
      case skir.PresentationElement_setInputWrapper(:final value):
        if (value.itemPresentation case final child?) {
          final address =
              aliases.resolve(value.control.binding)?.items ??
              AuthoredBindingAddress(
                root: AuthoredBindingRoot.local(value.itemBinding.id),
                path: const [],
              );
          yield* walk(child, {...aliases, value.itemBinding.id: address});
        }
      case skir.PresentationElement_mapInputWrapper(:final value):
        final address = aliases.resolve(value.control.binding)?.items;
        if (value.keyPresentation case final child?) {
          yield* walk(child, {
            ...aliases,
            value.keyBinding.id:
                address?.append([skir.PathSegment.mapKey]) ??
                AuthoredBindingAddress(
                  root: AuthoredBindingRoot.local(value.keyBinding.id),
                  path: const [],
                ),
          });
        }
        if (value.valuePresentation case final child?) {
          yield* walk(child, {
            ...aliases,
            value.valueBinding.id:
                address?.append([skir.PathSegment.mapValue]) ??
                AuthoredBindingAddress(
                  root: AuthoredBindingRoot.local(value.valueBinding.id),
                  path: const [],
                ),
          });
        }
      case skir.PresentationElement_partReadWrapper(:final value):
        yield* walk(value.child, {
          ...aliases,
          value.binding.id: AuthoredBindingAddress(
            root: AuthoredBindingRoot.local(
              value.binding.id,
              origin: node.nodeId,
            ),
            path: const [],
          ),
        });
      case skir.PresentationElement_repeatedWrapper(:final value):
        final source = switch (value.source) {
          skir.ExpressionNode_inputWrapper(:final value) => aliases.resolve(
            skir.BindingRef(bindingId: value.binding, path: value.path),
          ),
          _ => null,
        };
        final address =
            source?.items ??
            AuthoredBindingAddress(
              root: AuthoredBindingRoot.local(
                value.itemBinding.id,
                origin: node.nodeId,
              ),
              path: const [],
            );
        yield* walk(value.presentation.item, {
          ...aliases,
          value.itemBinding.id: address,
        });
        if (source != null) {
          yield* walk(value.presentation.item, {
            ...aliases,
            value.itemBinding.id: address.append([skir.PathSegment.mapValue]),
          });
        }
        if (value.presentation.empty case final child?) {
          yield* walk(child, aliases);
        }
        if (value.presentation.separator case final child?) {
          yield* walk(child, aliases);
        }
      case skir.PresentationElement_liveWrapper(:final value):
        // A live value has no authored place, also where its binding hides one.
        final nested = {...aliases}
          ..remove(value.valueBinding.id)
          ..remove(value.reasonBinding.id);
        for (final child in [
          value.present,
          value.absent,
          ?value.loading,
          ?value.unavailable,
        ]) {
          yield* walk(child, nested);
        }
      case skir.PresentationElement_collectionLookupWrapper(:final value):
        final definition = sources[value.sourceId];
        final address = AuthoredBindingAddress(
          root: AuthoredBindingRoot.collection(value.sourceId),
          path: const [AuthoredPathStep.item()],
        );
        yield* walk(value.found, {
          ...aliases,
          if (definition != null) definition.rowBinding.id: address,
        });
        yield* walk(value.missing, aliases);
        if (value.loading case final child?) {
          yield* walk(child, aliases);
        }
      case skir.PresentationElement_collectionGraphWrapper(:final value):
        final definition = sources[value.sourceId];
        final source = AuthoredBindingAddress(
          root: AuthoredBindingRoot.collection(value.sourceId),
          path: const [],
        );
        final address = source.items;
        final nested = {
          ...aliases,
          if (definition != null) definition.rowBinding.id: address,
          value.childrenBinding.id: source,
        };
        yield* walk(value.node, nested);
        yield* walk(value.rootSequence.item, nested);
        yield* walk(value.children.item, {
          ...nested,
          value.childBinding.id: address,
        });
        for (final child in [
          value.rootSequence.empty,
          value.rootSequence.separator,
          value.children.empty,
          value.children.separator,
        ]) {
          if (child != null) {
            yield* walk(child, aliases);
          }
        }
      default:
        for (final child in node.presentationBodyNodes) {
          yield* walk(child, aliases);
        }
    }
    for (final child in node.presentationDecorationNodes(
      includeControlPrefix: includeRootPrefix,
    )) {
      yield* walk(child, aliases);
    }
  }

  Iterable<AuthoredBindingUse> _search(
    skir.SearchProvider provider,
    Map<skir.ExpressionBindingId, AuthoredBindingAddress> aliases,
    String origin,
  ) sync* {
    AuthoredBindingAddress foreign(skir.ExpressionBindingId binding) =>
        AuthoredBindingAddress(
          root: AuthoredBindingRoot.local(binding, origin: origin),
          path: const [],
        );
    Iterable<AuthoredBindingUse> result(
      skir.SearchResultMapping mapping,
      Map<skir.ExpressionBindingId, AuthoredBindingAddress> environment,
    ) sync* {
      final nested = {
        ...environment,
        mapping.rowBinding.id: foreign(mapping.rowBinding.id),
        mapping.keyBinding.id: foreign(mapping.keyBinding.id),
      };
      yield* walk(mapping.presentation, nested);
    }

    if (provider.resultMapping case final mapping?) {
      yield* result(mapping, switch (provider) {
        skir.SearchProvider_httpJsonWrapper(:final value) => {
          ...aliases,
          for (final context in value.contextBindings)
            context.binding.id: foreign(context.binding.id),
        },
        _ => aliases,
      });
    }
    for (final child in provider.childProviders) {
      yield* _search(child, aliases, origin);
    }
  }
}
