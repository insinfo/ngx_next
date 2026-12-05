// The "ngx build" step of the dev server pipeline, behind an interface so
// the server does not depend on the template compiler (and tests can fake
// it). The real implementation is in ngx_build_step.dart.
import 'diagnostics.dart';

class BuildStepResult {
  BuildStepResult({
    this.diagnostics = const [],
    this.changedOutputs = const {},
    this.elapsed = Duration.zero,
    this.summary = '',
  });

  /// Errors and warnings reported by the template compiler.
  final List<Diagnostic> diagnostics;

  /// Absolute paths of generated files that were written or deleted. The web
  /// compiler must treat them as changed sources.
  final Set<String> changedOutputs;
  final Duration elapsed;

  /// One-line summary for the terminal (BuildStats.toString()).
  final String summary;

  bool get hasErrors => diagnostics.any((d) => d.isError);
}

abstract class NgxBuildStep {
  /// Builds the package. [changedPaths] (absolute paths) enables an
  /// incremental build; null means a full rebuild.
  Future<BuildStepResult> build({Set<String>? changedPaths});

  Future<void> dispose();
}

/// A build step that does nothing (projects without components, tests).
class NoopBuildStep implements NgxBuildStep {
  @override
  Future<BuildStepResult> build({Set<String>? changedPaths}) async => BuildStepResult();

  @override
  Future<void> dispose() async {}
}
