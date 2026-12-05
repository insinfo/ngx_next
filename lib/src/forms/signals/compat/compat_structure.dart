// Port of angular/packages/forms/signals/compat/src/compat_structure.ts.
import '../../../core/signals/signals.dart';
import '../../model/model.dart' show AbstractControl;
import '../errors.dart';
import '../field/manager.dart';
import '../field/node.dart';
import '../field/structure.dart';
import 'compat_field_node.dart';

/// Field node options also exposing the classic control of a compat node
/// (implemented by [CompatRootFieldNodeOptions] and
/// [CompatChildFieldNodeOptions]).
///
/// (`FieldNodeOptions` is sealed, so this interface cannot extend it: the
/// options themselves are [nodeOptions].)
abstract interface class CompatFieldNodeOptions {
  /// The classic control the compat node proxies.
  Signal<AbstractControl<Object?>> get control;

  /// These options, as [FieldNodeOptions].
  FieldNodeOptions get nodeOptions;
}

/// Root field node options also exposing the classic control.
class CompatRootFieldNodeOptions extends RootFieldNodeOptions implements CompatFieldNodeOptions {
  CompatRootFieldNodeOptions({
    required super.pathNode,
    required super.logic,
    required super.value,
    required super.fieldManager,
    required super.fieldAdapter,
    required this.control,
  });

  @override
  final Signal<AbstractControl<Object?>> control;

  @override
  FieldNodeOptions get nodeOptions => this;
}

/// Child field node options also exposing the classic control.
class CompatChildFieldNodeOptions extends ChildFieldNodeOptions implements CompatFieldNodeOptions {
  CompatChildFieldNodeOptions({
    required super.parent,
    required super.pathNode,
    required super.logic,
    required super.initialKeyInParent,
    required super.identityInParent,
    required super.fieldAdapter,
    required this.control,
  });

  @override
  final Signal<AbstractControl<Object?>> control;

  @override
  FieldNodeOptions get nodeOptions => this;
}

/// Copies [options] adding [control] (Angular's `{...options, control}`).
CompatFieldNodeOptions withControl(FieldNodeOptions options, Signal<AbstractControl<Object?>> control) {
  return switch (options) {
    RootFieldNodeOptions() => CompatRootFieldNodeOptions(
        pathNode: options.pathNode,
        logic: options.logic,
        value: options.value,
        fieldManager: options.fieldManager,
        fieldAdapter: options.fieldAdapter,
        control: control,
      ),
    ChildFieldNodeOptions() => CompatChildFieldNodeOptions(
        parent: options.parent,
        pathNode: options.pathNode,
        logic: options.logic,
        initialKeyInParent: options.initialKeyInParent,
        identityInParent: options.identityInParent,
        fieldAdapter: options.fieldAdapter,
        control: control,
      ),
  };
}

/// The parent of a node, if it has one.
FieldNode? _getParentFromOptions(FieldNodeOptions options) => switch (options) {
      RootFieldNodeOptions() => null,
      ChildFieldNodeOptions() => options.parent,
    };

/// The field manager of a form, from the options of any of its nodes.
FormFieldManager _getFieldManagerFromOptions(FieldNodeOptions options) => switch (options) {
      RootFieldNodeOptions() => options.fieldManager,
      ChildFieldNodeOptions() => options.parent.structure.root.structure.fieldManager,
    };

/// A writable signal synced to the (raw) value of the classic control of
/// [options]; writes go to `control.setValue`.
WritableSignal<Object?> _getControlValueSignal(CompatFieldNodeOptions options) {
  final value = extractControlPropToSignal<Object?>(
    options,
    (control, destroy) => controlStreamSignal<Object?>(control.valueChanges, control.getRawValue, destroy),
  );
  return _CompatValueSignal(value, options.control);
}

final class _CompatValueSignal implements WritableSignal<Object?> {
  _CompatValueSignal(this._value, this._control);

  final Signal<Object?> _value;
  final Signal<AbstractControl<Object?>> _control;

  @override
  @pragma('vm:prefer-inline')
  Object? call() => _value();

  @override
  void set(Object? value) => _control().setValue(value);

  @override
  void update(Object? Function(Object? value) updateFn) => set(updateFn(_value()));

  @override
  Signal<Object?> asReadonly() => _value;

  @override
  String toString() => '[CompatValueSignal: ${untracked(_value.call)}]';
}

/// Compat version of [FieldNodeStructure]:
/// - it has no children;
/// - it wraps a classic control and proxies its value.
class CompatStructure extends FieldNodeStructure {
  CompatStructure(FieldNode node, CompatFieldNodeOptions options)
      : super(options.nodeOptions.logic, node, _noChildNode) {
    final nodeOptions = options.nodeOptions;
    value = _getControlValueSignal(options);
    parent = _getParentFromOptions(nodeOptions);
    root = parent?.structure.root ?? node;
    fieldManager = _getFieldManagerFromOptions(nodeOptions);

    if (nodeOptions is ChildFieldNodeOptions) {
      final signals = createKeyOrOrphanSignals(nodeOptions.identityInParent, nodeOptions.initialKeyInParent);
      keyInParent = signals.keyInParent;
      isOrphaned = signals.isOrphaned;
      final parentPathKeys = parent!.structure.pathKeys;
      pathKeys = computed<List<String>>(() => [...parentPathKeys(), keyInParent()]);
    } else {
      keyInParent = rootKeyInParent;
      isOrphaned = falseSignal;
      pathKeys = rootPathKeys;
    }
  }

  static FieldNode _noChildNode(String key, TrackingKey? trackingKey, bool isArray) {
    throw SignalFormsError(SignalFormsErrorCode.compatNoChildren, "Compat nodes don't have children.");
  }

  @override
  late final WritableSignal<Object?> value;
  @override
  late final Signal<String> keyInParent;
  @override
  late final FieldNode root;
  @override
  late final Signal<List<String>> pathKeys;
  @override
  late final FieldNode? parent;
  @override
  late final FormFieldManager fieldManager;
  @override
  late final Signal<bool> isOrphaned;

  /// Compat nodes have no children (Angular's `childrenMap = computed(() =>
  /// undefined)`; it is never written).
  @override
  final WritableSignal<ChildrenData?> childrenMap = signal<ChildrenData?>(null);

  @override
  List<FieldNode> children() => const [];

  @override
  List<FieldNode> materializedChildren() => const [];

  @override
  FieldNode? getChild(Object key) => null;
}
