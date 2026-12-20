// Port of angular/packages/core/src/webmcp/types.ts.
import 'dart:async';

import '../resource/resource.dart' show ResourceAbortSignal;

/// The client context of a WebMCP tool execution (Angular's `WebMcpClient`).
final class WebMcpClient {
  const WebMcpClient(this.signal);

  /// Aborted when the agent cancels the execution or the tool is
  /// unregistered.
  final ResourceAbortSignal signal;
}

/// The execute function of a WebMCP tool. [args] are the arguments sent by
/// the agent, as decoded JSON; the result (encodable as JSON, typically a
/// `String`) is returned to it.
typedef WebMcpToolExecute = FutureOr<Object?> Function(Map<String, Object?> args, WebMcpClient client);

/// Hints about a tool for the agent. Null hints are not sent.
final class WebMcpToolAnnotations {
  const WebMcpToolAnnotations({this.readOnlyHint, this.untrustedContentHint, this.consequentialHint, this.debugging});

  /// The tool does not modify its environment.
  final bool? readOnlyHint;

  /// The output of the tool may contain untrusted content.
  final bool? untrustedContentHint;

  /// The tool has consequences the user should confirm.
  final bool? consequentialHint;

  /// The tool is meant for debugging by developers.
  final bool? debugging;

  Map<String, Object?> toJson() => {
        if (readOnlyHint != null) 'readOnlyHint': readOnlyHint,
        if (untrustedContentHint != null) 'untrustedContentHint': untrustedContentHint,
        if (consequentialHint != null) 'consequentialHint': consequentialHint,
        if (debugging != null) 'debugging': debugging,
      };
}

/// Describes and implements a WebMCP tool for an agent to invoke.
final class WebMcpToolDescriptor {
  const WebMcpToolDescriptor({
    required this.name,
    required this.description,
    required this.execute,
    this.title,
    this.inputSchema,
    this.outputSchema,
    this.annotations,
  });

  /// The unique name of the tool.
  final String name;

  /// What the tool does, for the agent.
  final String description;

  /// The name shown to the user.
  final String? title;

  /// JSON schema of the arguments of [execute].
  final Map<String, Object?>? inputSchema;

  /// JSON schema of the result, for the agent only: the result of [execute]
  /// is not validated against it.
  final Map<String, Object?>? outputSchema;

  final WebMcpToolAnnotations? annotations;

  /// Implements the tool.
  final WebMcpToolExecute execute;
}
