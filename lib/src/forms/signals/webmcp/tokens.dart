// Port of angular/packages/forms/signals/src/webmcp/tokens.ts.
// ignore_for_file: constant_identifier_names
import '../../../core/di/injector.dart';
import '../api/structure.dart';
import '../api/types.dart';

/// Registers a form as a WebMCP tool.
typedef RegisterWebMcpForm = void Function(FieldTree<Object?> form, WebMcpToolOptions options);

/// Provided by `provideExperimentalWebMcpForms()`.
// TODO(forms): port webmcp/{provide,register,schema}.ts
// (`provideExperimentalWebMcpForms`): it registers forms with the browser's
// `navigator.modelContext` WebMCP API and derives a JSON schema from the
// form; needs a browser-platform hook (package:web) outside this
// platform-neutral library.
const InjectionToken<RegisterWebMcpForm> REGISTER_WEBMCP_FORM =
    InjectionToken<RegisterWebMcpForm>('REGISTER_WEBMCP_FORM');
