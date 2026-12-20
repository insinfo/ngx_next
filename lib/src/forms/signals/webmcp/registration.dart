// Port of angular/packages/forms/signals/src/webmcp/registration.ts.
import 'dart:async';

import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../../../core/webmcp/declare_tool.dart';
import '../../../core/webmcp/types.dart';
import '../api/structure.dart';
import '../api/types.dart';
import '../field/node.dart';
import 'tokens.dart';

Future<void> _registerWebMcpForm(FieldTree<Object?> form, WebMcpToolOptions options) {
  final injector = inject<Injector>(Injector);
  // Deferred until the context is fully initialized: the model may derive
  // from a required input.
  final registered = Completer<void>();
  effect((_) {
    untracked(() => registered.complete(_initWebMcpForm(form as FieldNode, options, injector)));
  });
  return registered.future;
}

const Map<String, Object?> _formOutputSchema = {
  'type': 'object',
  'properties': {
    'success': {'type': 'boolean', 'description': 'Whether the form was submitted successfully.'},
    'errors': {
      'type': 'array',
      'items': {'type': 'string'},
      'description': 'Validation error messages if the submission failed.',
    },
  },
  'required': ['success'],
  'additionalProperties': false,
};

Future<void> _initWebMcpForm(FieldNode node, WebMcpToolOptions options, Injector injector) async {
  final inputSchema = inferFormJsonSchema(node);
  if (inputSchema == null) {
    throw StateError('Could not accurately infer WebMCP schema for form "${options.name}". '
        'Ensure that the form model does not contain null, empty lists, or unsupported types.');
  }

  await declareExperimentalWebMcpTool(
      WebMcpToolDescriptor(
        name: options.name,
        description: options.description,
        inputSchema: inputSchema,
        outputSchema: _formOutputSchema,
        annotations: WebMcpToolAnnotations(
          consequentialHint: options.consequentialHint,
          // Submitting a form is assumed to change something: never
          // read-only.
          readOnlyHint: false,
          // The response is written by the framework or comes from the
          // validation errors of the application, which are trusted.
          untrustedContentHint: false,
          // Forms are for end users, not debugging tools.
          debugging: false,
        ),
        execute: (args, client) async {
          // Fill the form with the values of the agent and submit it.
          node.value.set(args);
          if (await submit(node.fieldTree)) return {'success': true};
          return {
            'success': false,
            'errors': [
              for (final error in node.errorSummary())
                [
                  if (error.fieldTree case final FieldNode field when field.structure.pathKeys().isNotEmpty)
                    field.structure.pathKeys().join('.'),
                  error.message ?? error.kind,
                ].join(': '),
            ],
          };
        },
      ),
      injector);
}

/// The JSON schema of the value of [node], or null when it cannot be
/// inferred: the type behind a null, an empty list or a value that is not
/// JSON is unknown.
Map<String, Object?>? inferFormJsonSchema(FieldNode node) {
  final Object? value = node.value();
  switch (value) {
    case String():
      return {'type': 'string'};
    case num():
      return {'type': 'number'};
    case bool():
      return {'type': 'boolean'};
    case List<Object?>():
      // The type of the first item.
      if (value.isEmpty) return null;
      final first = node.structure.getChild('0');
      final items = first == null ? null : inferFormJsonSchema(first);
      return items == null ? null : {'type': 'array', 'items': items};
    case Map<Object?, Object?>():
      final properties = <String, Object?>{};
      final required = <String>[];
      for (final child in node.structure.children()) {
        final key = child.keyInParent();
        final schema = inferFormJsonSchema(child);
        if (schema == null) return null;
        properties[key] = schema;
        if (child.required()) required.add(key);
      }
      return {'type': 'object', 'properties': properties, 'required': required, 'additionalProperties': false};
    default:
      return null;
  }
}

/// Registers the signal forms with `experimentalWebMcpTool` as WebMCP tools
/// (experimental).
EnvironmentProviders provideExperimentalWebMcpForms() => makeEnvironmentProviders(const [
      ValueProvider(REGISTER_WEBMCP_FORM, _registerWebMcpForm),
    ]);
