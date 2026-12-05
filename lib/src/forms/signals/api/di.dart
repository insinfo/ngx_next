// Port of angular/packages/forms/signals/src/api/di.ts and field/di.ts.
// ignore_for_file: constant_identifier_names
import '../../../core/di/injector.dart';
import 'types.dart';

/// Global configuration of signal forms.
class SignalFormsConfig {
  const SignalFormsConfig({this.classes = const {}});

  /// CSS classes added to `[formField]` hosts while the predicate holds,
  /// e.g. `{'ng-invalid': (f) => f.state().invalid()}`.
  final Map<String, bool Function(FormFieldBinding formField)> classes;
}

/// Token of the [SignalFormsConfig].
const InjectionToken<SignalFormsConfig> SIGNAL_FORMS_CONFIG = InjectionToken<SignalFormsConfig>('SIGNAL_FORMS_CONFIG');

/// Provides the signal forms [config].
List<Provider> provideSignalFormsConfig(SignalFormsConfig config) => [ValueProvider(SIGNAL_FORMS_CONFIG, config)];
