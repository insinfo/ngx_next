// Port of angular/packages/forms/signals/src/field/manager.ts.
import '../../../core/application_ref.dart' show APP_ID;
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../api/types.dart';
import 'structure.dart';

int _nextFormId = 0;

/// Manages the field structures of one form.
class FormFieldManager {
  FormFieldManager(this.injector, String? rootName, this.submitOptions)
      : rootName = rootName ?? '${injector.get<String?>(APP_ID, optional: true) ?? 'ng'}.form${_nextFormId++}';

  final Injector injector;

  /// Called after a field value of this form is written through
  /// `FieldState.value` (Angular's `wrapFieldTreeForSyncUpdates`, which
  /// `SignalFormControl` uses to update its classic parent synchronously).
  void Function()? valueWriteListener;
  final String rootName;
  final FormSubmitOptions<Object?>? submitOptions;

  /// Every live child structure of the form.
  final Set<FieldNodeStructure> structures = {};

  /// Destroys structures that are no longer reachable from [root] (for
  /// example removed array items), releasing their injectors.
  void createFieldManagementEffect(FieldNodeStructure root) {
    final ref = effect((_) {
      final live = <FieldNodeStructure>{};
      _markStructuresLive(root, live);
      final dead = <FieldNodeStructure>[];
      for (final s in structures) {
        if (!live.contains(s)) dead.add(s);
      }
      for (final s in dead) {
        structures.remove(s);
        untracked(s.destroy);
      }
    }, manualCleanup: true);
    final destroyRef = injector.get<DestroyRef?>(DestroyRef, optional: true);
    if (destroyRef != null) {
      destroyRef.onDestroy(ref.destroy);
    }
  }

  void _markStructuresLive(FieldNodeStructure structure, Set<FieldNodeStructure> live) {
    live.add(structure);
    for (final child in structure.materializedChildren()) {
      _markStructuresLive(child.structure, live);
    }
  }
}
