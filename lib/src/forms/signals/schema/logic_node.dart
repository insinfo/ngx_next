// Port of angular/packages/forms/signals/src/schema/logic_node.ts.
import '../api/rules/metadata.dart';
import '../errors.dart';
import '../field/resolution.dart';
import 'logic.dart';

/// Builds the logic tree of a schema.
abstract class AbstractLogicNodeBuilder {
  AbstractLogicNodeBuilder(this.depth);

  /// Depth of this builder in the field tree.
  final int depth;

  void addHiddenRule(RawLogicFn logic);
  void addDisabledReasonRule(RawLogicFn logic);
  void addReadonlyRule(RawLogicFn logic);
  void addSyncErrorRule(RawLogicFn logic);
  void addSyncTreeErrorRule(RawLogicFn logic);
  void addAsyncErrorRule(RawLogicFn logic);
  void addMetadataRule(MetadataKey<Object?, Object?, Object?> key, RawLogicFn logic);
  LogicNodeBuilder getChild(Object key);
  bool hasLogic(AbstractLogicNodeBuilder builder);
  bool hasRules();
  bool anyChildHasLogic();

  LogicNode build() => LeafLogicNode(this, const [], 0);
}

class _BuilderEntry {
  _BuilderEntry(this.builder, [this.predicate]);
  final AbstractLogicNodeBuilder builder;
  final Predicate? predicate;
}

/// A logic builder that can merge in other builders (schemas).
class LogicNodeBuilder extends AbstractLogicNodeBuilder {
  LogicNodeBuilder(super.depth);

  NonMergeableLogicNodeBuilder? _current;
  final List<_BuilderEntry> all = [];

  @override
  void addHiddenRule(RawLogicFn logic) => _getCurrent().addHiddenRule(logic);
  @override
  void addDisabledReasonRule(RawLogicFn logic) => _getCurrent().addDisabledReasonRule(logic);
  @override
  void addReadonlyRule(RawLogicFn logic) => _getCurrent().addReadonlyRule(logic);
  @override
  void addSyncErrorRule(RawLogicFn logic) => _getCurrent().addSyncErrorRule(logic);
  @override
  void addSyncTreeErrorRule(RawLogicFn logic) => _getCurrent().addSyncTreeErrorRule(logic);
  @override
  void addAsyncErrorRule(RawLogicFn logic) => _getCurrent().addAsyncErrorRule(logic);
  @override
  void addMetadataRule(MetadataKey<Object?, Object?, Object?> key, RawLogicFn logic) =>
      _getCurrent().addMetadataRule(key, logic);

  @override
  LogicNodeBuilder getChild(Object key) {
    // When a dynamic child is requested after static children were added,
    // start a new non-mergeable builder so that the dynamic logic only
    // applies in the right order.
    if (identical(key, dynamicKey)) {
      final children = _getCurrent().children;
      if (children.length > (children.containsKey(dynamicKey) ? 1 : 0)) {
        _current = null;
      }
    }
    return _getCurrent().getChild(key);
  }

  @override
  bool hasLogic(AbstractLogicNodeBuilder builder) {
    if (identical(this, builder)) return true;
    for (final e in all) {
      if (e.builder.hasLogic(builder)) return true;
    }
    return false;
  }

  @override
  bool hasRules() => all.isNotEmpty;

  @override
  bool anyChildHasLogic() {
    for (final e in all) {
      if (e.builder.anyChildHasLogic()) return true;
    }
    return false;
  }

  /// Merges [other] into this builder, optionally under [predicate].
  void mergeIn(LogicNodeBuilder other, [Predicate? predicate]) {
    if (predicate != null) {
      all.add(_BuilderEntry(other, Predicate(setBoundPathDepthForResolution(predicate.fn, depth), predicate.path)));
    } else {
      all.add(_BuilderEntry(other));
    }
    _current = null;
  }

  NonMergeableLogicNodeBuilder _getCurrent() {
    var current = _current;
    if (current == null) {
      current = _current = NonMergeableLogicNodeBuilder(depth);
      all.add(_BuilderEntry(current));
    }
    return current;
  }

  static LogicNodeBuilder newRoot() => LogicNodeBuilder(0);
}

/// A builder holding logic directly.
class NonMergeableLogicNodeBuilder extends AbstractLogicNodeBuilder {
  NonMergeableLogicNodeBuilder(super.depth);

  final LogicContainer logic = LogicContainer([]);
  final Map<Object, LogicNodeBuilder> children = {};

  @override
  void addHiddenRule(RawLogicFn logic) => this.logic.hidden.push(setBoundPathDepthForResolution(logic, depth));
  @override
  void addDisabledReasonRule(RawLogicFn logic) =>
      this.logic.disabledReasons.push(setBoundPathDepthForResolution(logic, depth));
  @override
  void addReadonlyRule(RawLogicFn logic) => this.logic.readonly.push(setBoundPathDepthForResolution(logic, depth));
  @override
  void addSyncErrorRule(RawLogicFn logic) => this.logic.syncErrors.push(setBoundPathDepthForResolution(logic, depth));
  @override
  void addSyncTreeErrorRule(RawLogicFn logic) =>
      this.logic.syncTreeErrors.push(setBoundPathDepthForResolution(logic, depth));
  @override
  void addAsyncErrorRule(RawLogicFn logic) => this.logic.asyncErrors.push(setBoundPathDepthForResolution(logic, depth));
  @override
  void addMetadataRule(MetadataKey<Object?, Object?, Object?> key, RawLogicFn logic) =>
      this.logic.getMetadata(key).push(setBoundPathDepthForResolution(logic, depth));

  @override
  LogicNodeBuilder getChild(Object key) => children.putIfAbsent(key, () => LogicNodeBuilder(depth + 1));

  @override
  bool hasLogic(AbstractLogicNodeBuilder builder) => identical(this, builder);

  @override
  bool hasRules() => logic.hasAnyLogic() || children.isNotEmpty;

  @override
  bool anyChildHasLogic() {
    for (final child in children.values) {
      if (child.hasRules()) return true;
    }
    return false;
  }
}

/// The logic of one field, resolved from the builders.
abstract class LogicNode {
  LogicContainer get logic;
  LogicNode getChild(Object key);
  bool hasLogic(AbstractLogicNodeBuilder builder);
  bool hasRules();
  bool anyChildHasLogic();
}

class LeafLogicNode implements LogicNode {
  LeafLogicNode(this._builder, this._predicates, this._depth)
      : logic = _builder != null ? _createLogic(_builder, _predicates, _depth) : LogicContainer([]);

  final AbstractLogicNodeBuilder? _builder;
  final List<BoundPredicate> _predicates;
  final int _depth;

  @override
  final LogicContainer logic;

  @override
  LogicNode getChild(Object key) {
    final builder = _builder;
    final childBuilders = builder != null ? _getAllChildBuilders(builder, key) : const <_ChildBuilder>[];
    if (childBuilders.isEmpty) {
      return LeafLogicNode(null, const [], _depth + 1);
    } else if (childBuilders.length == 1) {
      final c = childBuilders[0];
      return LeafLogicNode(
        c.builder,
        [..._predicates, for (final p in c.predicates) BoundPredicate(p, _depth)],
        _depth + 1,
      );
    } else {
      return CompositeLogicNode([
        for (final c in childBuilders)
          LeafLogicNode(
            c.builder,
            [..._predicates, for (final p in c.predicates) BoundPredicate(p, _depth)],
            _depth + 1,
          ),
      ]);
    }
  }

  @override
  bool hasLogic(AbstractLogicNodeBuilder builder) => _builder?.hasLogic(builder) ?? false;

  @override
  bool hasRules() => _builder?.hasRules() ?? false;

  @override
  bool anyChildHasLogic() => _builder?.anyChildHasLogic() ?? false;
}

class CompositeLogicNode implements LogicNode {
  CompositeLogicNode(this._all) : logic = LogicContainer([]) {
    for (final node in _all) {
      logic.mergeIn(node.logic);
    }
  }

  final List<LogicNode> _all;

  @override
  final LogicContainer logic;

  @override
  LogicNode getChild(Object key) => CompositeLogicNode([for (final c in _all) c.getChild(key)]);

  @override
  bool hasLogic(AbstractLogicNodeBuilder builder) => _all.any((n) => n.hasLogic(builder));

  @override
  bool hasRules() => _all.any((n) => n.hasRules());

  @override
  bool anyChildHasLogic() => _all.any((n) => n.anyChildHasLogic());
}

class _ChildBuilder {
  _ChildBuilder(this.builder, this.predicates);
  final LogicNodeBuilder builder;
  final List<Predicate> predicates;
}

List<_ChildBuilder> _getAllChildBuilders(AbstractLogicNodeBuilder builder, Object key) {
  if (builder is LogicNodeBuilder) {
    final out = <_ChildBuilder>[];
    for (final e in builder.all) {
      final children = _getAllChildBuilders(e.builder, key);
      final predicate = e.predicate;
      if (predicate != null) {
        for (final c in children) {
          out.add(_ChildBuilder(c.builder, [...c.predicates, predicate]));
        }
      } else {
        out.addAll(children);
      }
    }
    return out;
  } else if (builder is NonMergeableLogicNodeBuilder) {
    return [
      if (!identical(key, dynamicKey) && builder.children.containsKey(dynamicKey))
        _ChildBuilder(builder.getChild(dynamicKey), const []),
      if (builder.children.containsKey(key)) _ChildBuilder(builder.getChild(key), const []),
    ];
  }
  throw SignalFormsError(SignalFormsErrorCode.unknownBuilderType, 'Unknown LogicNodeBuilder type');
}

LogicContainer _createLogic(AbstractLogicNodeBuilder builder, List<BoundPredicate> predicates, int depth) {
  final logic = LogicContainer(predicates);
  if (builder is LogicNodeBuilder) {
    for (final e in builder.all) {
      final p = e.predicate;
      final node = LeafLogicNode(e.builder, p != null ? [...predicates, BoundPredicate(p, depth)] : predicates, depth);
      logic.mergeIn(node.logic);
    }
  } else if (builder is NonMergeableLogicNodeBuilder) {
    logic.mergeIn(builder.logic);
  } else {
    throw SignalFormsError(SignalFormsErrorCode.unknownBuilderType, 'Unknown LogicNodeBuilder type');
  }
  return logic;
}
