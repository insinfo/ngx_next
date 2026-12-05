// Port of angular/packages/forms/signals/src/field/util.ts.
import '../../../core/di/injector.dart';
import 'structure.dart';

bool shortCircuitFalse(bool value) => !value;
bool shortCircuitTrue(bool value) => value;

/// The injector of the form a node belongs to.
Injector getInjectorFromOptions(FieldNodeOptions options) {
  if (options is RootFieldNodeOptions) return options.fieldManager.injector;
  return (options as ChildFieldNodeOptions).parent.structure.root.structure.injector;
}
