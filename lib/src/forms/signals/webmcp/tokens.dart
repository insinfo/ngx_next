// Port of angular/packages/forms/signals/src/webmcp/tokens.ts.
// ignore_for_file: constant_identifier_names
import '../../../core/di/injector.dart';
import '../api/structure.dart';
import '../api/types.dart';

/// Registers a form as a WebMCP tool. Called in the injection context of the
/// form.
typedef RegisterWebMcpForm = Future<void> Function(FieldTree<Object?> form, WebMcpToolOptions options);

/// Provided by `provideExperimentalWebMcpForms()`.
const InjectionToken<RegisterWebMcpForm> REGISTER_WEBMCP_FORM =
    InjectionToken<RegisterWebMcpForm>('REGISTER_WEBMCP_FORM');
