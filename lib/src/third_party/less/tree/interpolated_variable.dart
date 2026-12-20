// Port of less.js `lib/less/tree/interpolated-variable.js`. Apache License 2.0, see LICENSE.

import '../parser/lookup_pattern.dart';
import 'namespace_value.dart';
import 'node.dart';
import 'property.dart';
import 'variable.dart';
import 'variable_call.dart';

final RegExp variableInterpolation = RegExp('@\\{($variableWithLookups)\\}');
final RegExp propertyInterpolation = RegExp(r'\$\{([\w-]+)\}');
final RegExp _lookupSegment = RegExp('\\[($lookupKey)\\]');

bool hasInterpolation(String text) =>
    (text.contains('@{') && variableInterpolation.hasMatch(text)) ||
    (text.contains(r'${') && propertyInterpolation.hasMatch(text));

/// The variable of `name[key][...]`, and the keys (null when there are none).
({String name, List<String>? lookups}) splitLookups(String raw) {
  final open = raw.indexOf('[');
  if (open == -1) return (name: raw, lookups: null);
  return (name: raw.substring(0, open), lookups: [for (final m in _lookupSegment.allMatches(raw)) m[1]!]);
}

/// The node of what `@{raw}` refers to.
Node resolveInterpolatedVariable(String raw, int? index, FileInfo? fileInfo) {
  final (:name, :lookups) = splitLookups(raw);
  if (lookups == null) return Variable('@$name', index, fileInfo);
  return NamespaceValue(VariableCall('@$name', index, fileInfo), lookups, index, fileInfo);
}

/// The node of what `${raw}` refers to.
Node resolveInterpolatedProperty(String raw, int? index, FileInfo? fileInfo) => Property('\$$raw', index, fileInfo);
