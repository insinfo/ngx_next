// Debug metadata of components and directives.
//
// Angular emits `ɵsetClassDebugInfo(Type, {className, filePath, lineNumber})`
// in dev mode and relies on JS reflection (`Object.keys`, property
// descriptors) to let DevTools read and edit instance state. Dart compiled
// to JS/Wasm has no reflection, so the ngx compiler also emits typed
// accessors for the public instance members of each component/directive.
//
// The definitions only reference this metadata from a const field that is
// read exclusively by dev-mode debug code; release builds never read it, so
// dart2js/dart2wasm drop the accessors.

/// Compiler-emitted debug metadata of a component/directive class.
class ClassDebugInfo {
  const ClassDebugInfo({required this.className, this.filePath, this.lineNumber, this.properties});

  /// Name of the class.
  final String className;

  /// Path of the declaring file relative to its package root.
  final String? filePath;

  /// 1-based line of the class declaration.
  final int? lineNumber;

  /// Accessors of the class' public instance members, in declaration order
  /// (superclass members first). Created lazily.
  final List<DebugProperty> Function()? properties;
}

/// Reads (and possibly writes) one public member of an instance.
class DebugProperty {
  const DebugProperty(this.name, this.read, {this.write, this.isGetter = false});

  /// Member name.
  final String name;

  /// Reads the member of an instance.
  final Object? Function(Object instance) read;

  /// Writes the member, for non-final fields and setters.
  final void Function(Object instance, Object? value)? write;

  /// Whether the member is a getter rather than a field (DevTools shows
  /// getters without evaluating them eagerly and never edits them).
  final bool isGetter;

  bool get isWritable => write != null;
}
