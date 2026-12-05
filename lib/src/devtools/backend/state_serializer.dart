// Port of ng-devtools-backend/src/lib/shared/state-serializer/
// (state-serializer.ts, serialized-descriptor-factory.ts, prop-type.ts) on
// top of the reflection-free DebugObjectAccess.
import '../../core/debug/debug.dart' show debugNodeAdapter, DebugSignalGraphNode;
import '../../core/signals/api.dart' show Signal, WritableSignal;
import '../protocol/messages.dart' as p;
import 'object_access.dart';

/// Default nesting serialized below a selected property (Angular's
/// `MAX_LEVEL`).
const int maxSerializationLevel = 1;

/// Properties never shown (Angular's ignore list).
const Set<String> _ignoreList = {'__ngContext__', '__ngSimpleChanges__'};

/// Classifies [prop] (Angular's `getPropType`).
p.PropType getPropType(Object? prop) {
  if (prop is Signal<Object?>) {
    final r = safelyReadSignalValue(prop);
    if (r.error != null) return p.PropType.unknown;
    prop = r.value;
  }
  if (prop == null) return p.PropType.nullType;
  if (prop is bool) return p.PropType.boolean;
  if (prop is num) return p.PropType.number;
  if (prop is String) return p.PropType.string;
  if (prop is BigInt) return p.PropType.bigInt;
  if (prop is Symbol) return p.PropType.symbol;
  if (prop is Function) return p.PropType.function;
  if (prop is DateTime) return p.PropType.date;
  if (prop is List) return p.PropType.array;
  if (prop is Set) return p.PropType.set;
  if (prop is Map) {
    // TODO(ngx): Dart has one Map type for JS objects and JS Maps; string
    // keyed maps are shown as objects (expandable), others as Map(n).
    return DebugObjectAccess.isObjectLikeMap(prop) ? p.PropType.object : p.PropType.map;
  }
  if (debugNodeAdapter.isNode(prop)) return p.PropType.htmlNode;
  return p.PropType.object;
}

/// `ContainerType` of [value].
String? getContainerType(Object? value) {
  if (value is WritableSignal<Object?>) return p.ContainerType.writableSignal;
  if (value is Signal<Object?>) return p.ContainerType.readonlySignal;
  return null;
}

const Set<p.PropType> _serializable = {
  p.PropType.boolean,
  p.PropType.string,
  p.PropType.nullType,
  p.PropType.number,
  p.PropType.object,
  p.PropType.undefined,
  p.PropType.unknown,
};

const Map<p.PropType, bool> _editableShallow = {
  p.PropType.string: true,
  p.PropType.bigInt: false,
  p.PropType.boolean: true,
  p.PropType.number: true,
  p.PropType.date: false,
  p.PropType.nullType: true,
  p.PropType.undefined: true,
  p.PropType.symbol: false,
  p.PropType.function: false,
  p.PropType.htmlNode: false,
  p.PropType.unknown: false,
  p.PropType.set: false,
  p.PropType.map: false,
  p.PropType.error: false,
};

String _truncate(String s, [int max = 20]) => s.length > max ? '${s.substring(0, max)}...' : s;

/// Angular's `typeToDescriptorPreview`.
String _preview(p.PropType type, Object? prop) {
  switch (type) {
    case p.PropType.array:
      return 'Array(${(prop as List).length})';
    case p.PropType.set:
      return 'Set(${(prop as Set).length})';
    case p.PropType.map:
      return 'Map(${(prop as Map).length})';
    case p.PropType.bigInt:
      return '${_truncate(prop.toString())}n';
    case p.PropType.boolean:
      return _truncate(prop.toString());
    case p.PropType.string:
      return '"$prop"';
    case p.PropType.function:
      return prop == null ? '(...)' : 'ƒ (...)';
    case p.PropType.htmlNode:
      return _nodePreview(prop!);
    case p.PropType.nullType:
      return 'null';
    case p.PropType.number:
      return prop.toString();
    case p.PropType.object:
      if (prop is Enum) return prop.toString();
      final name = prop is Map ? '' : '${DebugObjectAccess.className(prop!)} ';
      return name + (DebugObjectAccess.keys(prop).isNotEmpty ? '{...}' : '{}');
    case p.PropType.symbol:
      return prop.toString();
    case p.PropType.undefined:
      return 'undefined';
    case p.PropType.date:
      return prop is DateTime ? 'Date(${prop.toUtc().toIso8601String()})' : '$prop';
    case p.PropType.unknown:
      return 'unknown';
    case p.PropType.error:
      return '[⚠️ Error when retrieving the value]';
  }
}

/// `prop.constructor.name` of a DOM node (`HTMLDivElement`, `Text`, ...).
String _nodePreview(Object node) {
  final a = debugNodeAdapter;
  switch (a.nodeType(node)) {
    case 1:
      return 'HTMLElement<${a.nodeName(node)}>';
    case 3:
      return 'Text';
    case 8:
      return 'Comment';
    case 9:
      return 'HTMLDocument';
    default:
      return 'Node';
  }
}

String _getPreview(p.PropType type, Object? prop, String? containerType, bool isAccessor) {
  if (containerType != null) {
    final r = safelyReadSignalValue(prop as Signal<Object?>);
    if (r.error != null) return 'Signal(⚠️ Error): ${r.error}';
    final inner = _preview(type, r.value);
    return containerType == p.ContainerType.readonlySignal ? 'Readonly Signal($inner)' : 'Signal($inner)';
  }
  return isAccessor ? _preview(p.PropType.function, null) : _preview(type, prop);
}

/// Converts a serializable value to its wire form.
Object? _jsonValue(Object? v) {
  if (v is Signal<Object?>) v = safelyReadSignalValue(v).value;
  if (v == null || v is bool || v is String) return v;
  if (v is num) return v.isFinite ? v : v.toString();
  // Objects at a terminal level carry no value (the UI asks for nested
  // properties lazily).
  return null;
}

bool _isEditable(MemberInfo? info, p.PropType type, String? containerType) {
  if (containerType == p.ContainerType.readonlySignal) return false;
  // A writable signal is edited through `set`, whatever the field's
  // finality.
  if (containerType == null) {
    if (info?.isAccessor == true) return false;
    if (info != null && !info.writable) return false;
  }
  return _editableShallow[type] ?? false;
}

class _PropertyData {
  _PropertyData(this.prop)
      : type = getPropType(prop),
        containerType = getContainerType(prop);

  final Object? prop;
  final p.PropType type;
  final String? containerType;

  bool get isNested => type == p.PropType.array || type == p.PropType.object;
}

p.Descriptor _errorDescriptor() => p.Descriptor(
      type: p.PropType.error,
      value: '',
      hasValue: true,
      containerType: null,
      editable: false,
      expandable: false,
      preview: _preview(p.PropType.error, null),
    );

p.Descriptor _shallow(Object? instance, Object propName, _PropertyData data, bool isReadonly) {
  final info = DebugObjectAccess.info(instance, propName);
  final isAccessor = info?.isAccessor ?? false;
  final d = p.Descriptor(
    type: data.type,
    expandable: false,
    editable: _isEditable(info, data.type, data.containerType) && !isReadonly,
    preview: _getPreview(data.type, data.prop, data.containerType, isAccessor),
    containerType: data.containerType,
  );
  if (_serializable.contains(data.type)) {
    d.value = _jsonValue(data.prop);
    d.hasValue = true;
  }
  return d;
}

typedef _Continuation = p.Descriptor Function(
    Object? instance, Object propName, bool isReadonly, int currentLevel, int level);

p.Descriptor _levelDescriptor(
    Object? instance, Object propName, _PropertyData data, int currentLevel, int level, _Continuation continuation) {
  final info = DebugObjectAccess.info(instance, propName);
  final isAccessor = info?.isAccessor ?? false;
  final d = p.Descriptor(
    type: data.type,
    editable: false,
    expandable: !isAccessor && DebugObjectAccess.keys(data.prop).isNotEmpty,
    preview: _getPreview(data.type, data.prop, data.containerType, isAccessor),
    containerType: data.containerType,
  );
  if (currentLevel < level) {
    final value = unwrapSignal(data.prop);
    final readonly = data.prop is Signal<Object?>;
    if (data.type == p.PropType.array) {
      d.value = [
        for (var i = 0; i < (value as List).length; i++) continuation(value, i, readonly, currentLevel + 1, level)
      ];
    } else {
      d.value = <String, p.Descriptor>{
        for (final k in DebugObjectAccess.keys(value))
          if (!_ignoreList.contains('$k')) '$k': continuation(value, k, readonly, currentLevel + 1, level)
      };
    }
    d.hasValue = true;
  }
  return d;
}

p.Descriptor _nestedDescriptor(Object? instance, Object propName, _PropertyData data, int currentLevel, int level,
    List<p.NestedProp> nodes) {
  final info = DebugObjectAccess.info(instance, propName);
  final isAccessor = info?.isAccessor ?? false;
  final d = p.Descriptor(
    type: data.type,
    editable: false,
    expandable: !isAccessor && DebugObjectAccess.keys(data.prop).isNotEmpty,
    preview: _getPreview(data.type, data.prop, data.containerType, isAccessor),
    containerType: data.containerType,
  );
  if (nodes.isNotEmpty) {
    final value = unwrapSignal(data.prop);
    if (data.type == p.PropType.array) {
      d.value = [
        for (final n in nodes) _nestedSerializer(value, n.name, n.children, false, currentLevel + 1, level),
      ];
    } else {
      d.value = <String, p.Descriptor>{
        for (final n in nodes)
          if (DebugObjectAccess.has(value, n.name) && !_ignoreList.contains('${n.name}'))
            '${n.name}': _nestedSerializer(value, n.name, n.children, false, currentLevel + 1, level),
      };
    }
    d.hasValue = true;
  }
  return d;
}

p.Descriptor _levelSerializer(Object? instance, Object propName, bool isReadonly,
    [int currentLevel = 0, int level = maxSerializationLevel, _Continuation? continuation]) {
  final Object? value;
  try {
    value = DebugObjectAccess.read(instance, propName);
  } on Object {
    return _errorDescriptor();
  }
  final data = _PropertyData(value);
  if (data.isNested) {
    return _levelDescriptor(instance, propName, data, currentLevel, level, continuation ?? _levelSerializer);
  }
  return _shallow(instance, propName, data, isReadonly);
}

p.Descriptor _nestedSerializer(Object? instance, Object propName, List<p.NestedProp> nodes, bool isReadonly,
    [int currentLevel = 0, int level = maxSerializationLevel]) {
  instance = unwrapSignal(instance);
  if (currentLevel < level) {
    p.Descriptor continuation(Object? inst, Object name, bool readonly, int nestedLevel, int _) {
      final children = nodes.where((v) => '${v.name}' == '$name').firstOrNull?.children ?? const <p.NestedProp>[];
      return _nestedSerializer(inst, name, children, readonly, nestedLevel, level);
    }

    return _levelSerializer(instance, propName, isReadonly, currentLevel, level, continuation);
  }
  final Object? value;
  try {
    value = DebugObjectAccess.read(instance, propName);
  } on Object {
    return _errorDescriptor();
  }
  final data = _PropertyData(value);
  if (data.isNested) return _nestedDescriptor(instance, propName, data, currentLevel, level, nodes);
  return _shallow(instance, propName, data, isReadonly);
}

/// Top-level descriptors of [instance] (Angular's `serializeDirectiveState`).
Map<String, p.Descriptor> serializeDirectiveState(Object? instance) {
  final value = unwrapSignal(instance);
  final isReadonly = instance is Signal<Object?>;
  return {
    for (final k in DebugObjectAccess.keys(value))
      if (!_ignoreList.contains('$k')) '$k': _levelSerializer(value, k, isReadonly, 0, 0),
  };
}

/// Descriptor of a single value (Angular's `serializeValue`).
p.Descriptor serializeValue(Object? value, [int level = 0]) =>
    _levelSerializer(<String, Object?>{'value': value}, 'value', false, 0, level);

/// Descriptors of [instance] with the selected [props] expanded (Angular's
/// `deeplySerializeSelectedProperties`).
Map<String, p.Descriptor> deeplySerializeSelectedProperties(Object instance, List<p.NestedProp> props) {
  final isReadonly = instance is Signal<Object?>;
  final result = <String, p.Descriptor>{};
  for (final k in DebugObjectAccess.keys(instance)) {
    if (_ignoreList.contains('$k')) continue;
    final children = props.where((v) => '${v.name}' == '$k').firstOrNull?.children;
    result['$k'] =
        children == null ? _levelSerializer(instance, k, isReadonly) : _nestedSerializer(instance, k, children, isReadonly);
  }
  return result;
}

/// Wire form of a signal graph node (Angular's `serializeSignalNode`).
p.DebugSignalGraphNode serializeSignalNode(DebugSignalGraphNode node) => p.DebugSignalGraphNode(
      id: node.id,
      kind: node.kind.name,
      label: node.label,
      epoch: node.epoch,
      preview: serializeValue(node.value),
      debuggable: node.debuggableFn != null,
      watched: node.watched,
    );

/// Makes route data / transfer state structured-clone safe (Angular's
/// `sanitizeObject`): functions and other non-data become
/// `'[Non-serializable data]'`, cycles `'[Circular]'`.
Object? sanitizeObject(Object? value) {
  final seen = Set<Object>.identity();
  Object? recurse(Object? v) {
    v = unwrapSignal(v);
    if (v == null || v is bool || v is String) return v;
    if (v is num) return v.isFinite ? v : v.toString();
    if (v is Function || v is Symbol || v is BigInt) return '[Non-serializable data]';
    if (v is DateTime) return v.toIso8601String();
    if (v is Enum) return v.toString();
    if (!seen.add(v)) return '[Circular]';
    if (v is Iterable) return [for (final e in v) recurse(e)];
    if (v is Map) return {for (final e in v.entries) '${e.key}': recurse(e.value)};
    if (debugNodeAdapter.isNode(v)) return '[Non-serializable data]';
    final keys = DebugObjectAccess.keys(v);
    return {
      for (final k in keys)
        '$k': () {
          try {
            return recurse(DebugObjectAccess.read(v, k));
          } on Object {
            return '[Non-serializable data]';
          }
        }()
    };
  }

  return recurse(value);
}
