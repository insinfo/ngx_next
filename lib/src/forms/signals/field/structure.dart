// Port of angular/packages/forms/signals/src/field/structure.ts.
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../errors.dart';
import '../schema/logic_node.dart';
import '../schema/path_node.dart';
import '../util/deep_signal.dart';
import 'field_adapter.dart';
import 'manager.dart';
import 'node.dart';

const Object _orphanToken = _Orphan();

class _Orphan {
  const _Orphan();
}

final Signal<bool> _falseSignal = computed<bool>(() => false);

/// `false`, as a signal (the `isOrphaned` of root structures).
Signal<bool> get falseSignal => _falseSignal;

/// Identity of an array item (Angular's `TrackingKey`).
final class TrackingKey {
  TrackingKey(this.id);
  final int id;
  @override
  String toString() => 'id:$id';
}

int _globalId = 0;

typedef ChildNodeCtor = FieldNode Function(String key, TrackingKey? trackingKey, bool isArray);

/// One child of a structure.
class ChildData {
  ChildData(this.reader, this.node);
  final Signal<FieldNode?> reader;
  FieldNode node;
}

/// The materialized children of a structure. Copies share the maps (as the
/// JS object spread in Angular does); a new instance notifies dependents.
class ChildrenData {
  ChildrenData(this.byPropertyKey, [this.byTrackingKey]);
  final Map<String, ChildData> byPropertyKey;
  Map<TrackingKey, FieldNode>? byTrackingKey;

  ChildrenData copy() => ChildrenData(byPropertyKey, byTrackingKey);
}

/// Tree structure of a field: value, children, keys and injector.
abstract class FieldNodeStructure {
  FieldNodeStructure(this.logic, this.node, this.createChildNode);

  WritableSignal<ChildrenData?> get childrenMap;
  Signal<bool> get isOrphaned;
  WritableSignal<Object?> get value;
  Signal<String> get keyInParent;
  FormFieldManager get fieldManager;
  FieldNode get root;
  Signal<List<String>> get pathKeys;
  FieldNode? get parent;

  final LogicNode logic;
  final FieldNode node;
  final ChildNodeCtor createChildNode;

  /// Token identifying this structure's array item identities.
  final Object identitySymbol = Object();

  EnvironmentInjector? _injector;
  bool? _anyChildHasLogic;

  /// An injector for this field (resources of managed metadata live here).
  EnvironmentInjector get injector => _injector ??= Injector.create(providers: const [], parent: fieldManager.injector);

  /// The child fields, materializing them if needed.
  List<FieldNode> children() {
    _ensureChildrenMap();
    final map = childrenMap();
    if (map == null) return const [];
    return [for (final child in map.byPropertyKey.values) untracked(child.reader.call)!];
  }

  /// The child fields that already exist.
  List<FieldNode> materializedChildren() {
    final map = childrenMap();
    if (map == null) return const [];
    return [for (final child in map.byPropertyKey.values) child.node];
  }

  bool areChildrenMaterialized() => untracked(childrenMap.call) != null;

  void _ensureChildrenMap() {
    if (areChildrenMaterialized()) return;
    untracked(() {
      childrenMap.set(_computeChildrenMap(value(), childrenMap(), true));
    });
  }

  /// The child field [key] (`String` or array index), or null.
  FieldNode? getChild(Object key) {
    _ensureChildrenMap();
    final strKey = key.toString();
    var reader = untracked(childrenMap.call)?.byPropertyKey[strKey]?.reader;
    reader ??= _createReader(strKey);
    return reader();
  }

  /// Reduces over the children (tracking the children map).
  T reduceChildren<T>(T initialValue, T Function(FieldNode child, T value) fn, [bool Function(T value)? shortCircuit]) {
    final map = childrenMap();
    if (map == null) return initialValue;
    var value = initialValue;
    for (final child in map.byPropertyKey.values) {
      if (shortCircuit != null && shortCircuit(value)) break;
      value = fn(untracked(child.reader.call)!, value);
    }
    return value;
  }

  void destroy() => _injector?.destroy();

  ({Signal<String> keyInParent, Signal<bool> isOrphaned}) createKeyOrOrphanSignals(
      TrackingKey? identityInParent, String initialKeyInParent) {
    final parent = this.parent!;
    var lastKnownKey = initialKeyInParent;
    final keyOrOrphan = computed<Object>(() {
      if (parent.structure.isOrphaned()) return _orphanToken;
      final map = parent.structure.childrenMap();
      if (map == null) return _orphanToken;
      final lastKnownChild = map.byPropertyKey[lastKnownKey];
      if (lastKnownChild != null && identical(lastKnownChild.node, node)) return lastKnownKey;
      if (identityInParent == null) return _orphanToken;
      for (final entry in map.byPropertyKey.entries) {
        if (identical(entry.value.node, node)) return lastKnownKey = entry.key;
      }
      return _orphanToken;
    });
    final isOrphaned = computed<bool>(() => identical(keyOrOrphan(), _orphanToken));
    final keyInParent = computed<String>(() {
      final key = keyOrOrphan();
      if (identical(key, _orphanToken)) {
        if (identityInParent == null) {
          throw SignalFormsError(SignalFormsErrorCode.orphanFieldProperty,
              "Orphan field, looking for property '$initialKeyInParent' of ${_debugName(parent)}");
        }
        throw SignalFormsError(SignalFormsErrorCode.orphanFieldNotFound,
            "Orphan field, can't find element in array ${_debugName(parent)}");
      }
      return key as String;
    });
    return (keyInParent: keyInParent, isOrphaned: isOrphaned);
  }

  WritableSignal<ChildrenData?> createChildrenMap() => linkedSignalFrom<Object?, ChildrenData?>(
        source: value.call,
        computation: (v, previous) => _computeChildrenMap(v, previous?.value, false),
      );

  ChildrenData? _computeChildrenMap(Object? value, ChildrenData? prevData, bool forceMaterialize) {
    if (value is! Map && value is! List) return null;
    if (!forceMaterialize && prevData == null) {
      if (!(_anyChildHasLogic ??= logic.anyChildHasLogic())) return null;
    }
    final prev = prevData ?? ChildrenData(<String, ChildData>{});
    ChildrenData? materialized;
    final parentIsArray = value is List;
    if (value is List) {
      materialized = _maybeRemoveStaleArrayFields(prev, value, identitySymbol);
    } else {
      materialized = _maybeRemoveStaleObjectFields(prev, value as Map);
    }
    final int length;
    final List<Object?>? list;
    final List<MapEntry<Object?, Object?>>? entries;
    if (value is List) {
      list = value;
      entries = null;
      length = value.length;
    } else {
      list = null;
      entries = (value as Map).entries.toList(growable: false);
      length = entries.length;
    }
    for (var i = 0; i < length; i++) {
      final String key;
      final Object? childValue;
      if (list != null) {
        key = '$i';
        childValue = list[i];
      } else {
        final e = entries![i];
        key = e.key.toString();
        childValue = e.value;
      }
      TrackingKey? trackingKey;
      if (parentIsArray && childValue is Map) {
        final ids = trackingIdentities[childValue] ??= <Object, Object>{};
        trackingKey = (ids[identitySymbol] ??= TrackingKey(_globalId++)) as TrackingKey;
      }
      FieldNode? childNode;
      if (trackingKey != null) {
        if (!(prev.byTrackingKey?.containsKey(trackingKey) ?? false)) {
          final m = materialized ??= prev.copy();
          (m.byTrackingKey ??= <TrackingKey, FieldNode>{})[trackingKey] =
              createChildNode(key, trackingKey, parentIsArray);
        }
        childNode = (materialized ?? prev).byTrackingKey![trackingKey];
      }
      final child = prev.byPropertyKey[key];
      if (child == null) {
        final m = materialized ??= prev.copy();
        m.byPropertyKey[key] =
            ChildData(_createReader(key), childNode ?? createChildNode(key, trackingKey, parentIsArray));
      } else if (childNode != null && !identical(childNode, child.node)) {
        materialized ??= prev.copy();
        child.node = childNode;
      }
    }
    return materialized ?? prev;
  }

  Signal<FieldNode?> _createReader(String key) => computed<FieldNode?>(() => childrenMap()?.byPropertyKey[key]?.node);
}

/// Structure of the root field.
class RootFieldNodeStructure extends FieldNodeStructure {
  RootFieldNodeStructure(FieldNode node, LogicNode logic, this.fieldManager, this.value, ChildNodeCtor createChildNode)
      : super(logic, node, createChildNode) {
    childrenMap = createChildrenMap();
  }

  @override
  FieldNode? get parent => null;
  @override
  FieldNode get root => node;
  @override
  Signal<List<String>> get pathKeys => _rootPathKeys;
  @override
  Signal<String> get keyInParent => _rootKeyInParent;
  @override
  Signal<bool> get isOrphaned => _falseSignal;
  @override
  late final WritableSignal<ChildrenData?> childrenMap;
  @override
  final FormFieldManager fieldManager;
  @override
  final WritableSignal<Object?> value;
}

/// Structure of a child field.
class ChildFieldNodeStructure extends FieldNodeStructure {
  ChildFieldNodeStructure(FieldNode node, LogicNode logic, this.parent, TrackingKey? identityInParent,
      String initialKeyInParent, ChildNodeCtor createChildNode)
      : super(logic, node, createChildNode) {
    root = parent.structure.root;
    final signals = createKeyOrOrphanSignals(identityInParent, initialKeyInParent);
    isOrphaned = signals.isOrphaned;
    keyInParent = signals.keyInParent;
    final parentPathKeys = parent.structure.pathKeys;
    pathKeys = computed<List<String>>(() => [...parentPathKeys(), keyInParent()]);
    value = deepSignal(parent.structure.value, keyInParent);
    childrenMap = createChildrenMap();
    fieldManager.structures.add(this);
  }

  @override
  final FieldNode parent;
  @override
  late final FieldNode root;
  @override
  late final Signal<List<String>> pathKeys;
  @override
  late final Signal<String> keyInParent;
  @override
  late final WritableSignal<Object?> value;
  @override
  late final WritableSignal<ChildrenData?> childrenMap;
  @override
  late final Signal<bool> isOrphaned;
  @override
  FormFieldManager get fieldManager => root.structure.fieldManager;
}

/// Options to create a field node.
sealed class FieldNodeOptions {
  FieldNodeOptions(this.pathNode, this.logic, this.fieldAdapter);
  final FieldPathNode pathNode;
  final LogicNode logic;
  final FieldAdapter fieldAdapter;
}

class RootFieldNodeOptions extends FieldNodeOptions {
  RootFieldNodeOptions({
    required FieldPathNode pathNode,
    required LogicNode logic,
    required this.value,
    required this.fieldManager,
    required FieldAdapter fieldAdapter,
  }) : super(pathNode, logic, fieldAdapter);
  final WritableSignal<Object?> value;
  final FormFieldManager fieldManager;
}

class ChildFieldNodeOptions extends FieldNodeOptions {
  ChildFieldNodeOptions({
    required this.parent,
    required FieldPathNode pathNode,
    required LogicNode logic,
    required this.initialKeyInParent,
    required this.identityInParent,
    required FieldAdapter fieldAdapter,
  }) : super(pathNode, logic, fieldAdapter);
  final FieldNode parent;
  final String initialKeyInParent;
  final TrackingKey? identityInParent;
}

final Signal<List<String>> _rootPathKeys = computed<List<String>>(() => const []);
final Signal<String> _rootKeyInParent = computed<String>(() {
  throw SignalFormsError(SignalFormsErrorCode.rootFieldNoParent, 'The top-level field in the form has no parent.');
});

/// The `pathKeys` of root structures.
Signal<List<String>> get rootPathKeys => _rootPathKeys;

/// The `keyInParent` of root structures (throws NG01905).
Signal<String> get rootKeyInParent => _rootKeyInParent;

String _debugName(FieldNode node) => '<root>.${node.structure.pathKeys().join('.')}';

ChildrenData? _maybeRemoveStaleArrayFields(ChildrenData prevData, List<Object?> value, Object identitySymbol) {
  ChildrenData? data;
  final oldKeys = prevData.byPropertyKey.keys.toSet();
  final byTracking = prevData.byTrackingKey;
  final oldTracking = byTracking?.keys.toSet();
  for (var i = 0; i < value.length; i++) {
    final childValue = value[i];
    oldKeys.remove('$i');
    if (oldTracking != null && childValue is Map) {
      final id = trackingIdentities[childValue]?[identitySymbol];
      if (id != null) oldTracking.remove(id);
    }
  }
  if (oldKeys.isNotEmpty) {
    data ??= prevData.copy();
    for (final key in oldKeys) {
      data.byPropertyKey.remove(key);
    }
  }
  if (oldTracking != null && oldTracking.isNotEmpty) {
    data ??= prevData.copy();
    for (final id in oldTracking) {
      data.byTrackingKey!.remove(id);
    }
  }
  return data;
}

ChildrenData? _maybeRemoveStaleObjectFields(ChildrenData prevData, Map<Object?, Object?> value) {
  ChildrenData? data;
  for (final key in prevData.byPropertyKey.keys.toList()) {
    if (!value.containsKey(key)) {
      data ??= prevData.copy();
      data.byPropertyKey.remove(key);
    }
  }
  return data;
}
