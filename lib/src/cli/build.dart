// `ngx build` / `ngx watch`: compiles every annotated library of a package
// into `*.ngx.dart` files. No build_runner, no package:analyzer.
import 'dart:async';
import 'dart:io';

import '../compiler/codegen/view_generator.dart';
import '../compiler/ngx/compiler.dart';
import '../compiler/ngx/metadata.dart' show NgxDiagnostic;
import '../compiler/ngx/program.dart';

class BuildOptions {
  BuildOptions(
      {required this.root,
      this.dirs = const ['lib', 'web', 'bin', 'test', 'example'],
      this.verbose = false,
      this.printDiagnostics = true,
      this.externalRuntimeStyles = false});
  final Directory root;
  final List<String> dirs;
  final bool verbose;

  /// Emits `styleUrls` as linked external stylesheets instead of inlining
  /// them (see `ViewGenerator.externalRuntimeStyles`).
  final bool externalRuntimeStyles;

  /// Whether [Builder.build] writes diagnostics to stderr (they are always
  /// available in [BuildStats.diagnostics]).
  final bool printDiagnostics;
}

class BuildStats {
  int scannedFiles = 0;
  int scannedBytes = 0;
  int compiledLibraries = 0;
  int writtenFiles = 0;
  int unchangedFiles = 0;
  int deletedFiles = 0;
  int errors = 0;
  int warnings = 0;
  Duration elapsed = Duration.zero;
  int peakRssBytes = 0;

  /// Errors and warnings of this build, in report order.
  final List<NgxDiagnostic> diagnostics = [];

  /// Generated files written (created or changed) by this build.
  final List<String> writtenPaths = [];

  /// Stale generated files removed by this build.
  final List<String> deletedPaths = [];

  @override
  String toString() {
    final mb = (scannedBytes / (1024 * 1024)).toStringAsFixed(2);
    return 'ngx: $scannedFiles files ($mb MB) scanned, $compiledLibraries libraries compiled, '
        '$writtenFiles written, $unchangedFiles unchanged, $deletedFiles removed, '
        '$errors errors, $warnings warnings in ${elapsed.inMilliseconds} ms '
        '(peak RSS ${(peakRssBytes / (1024 * 1024)).toStringAsFixed(0)} MB)';
  }
}

/// One incremental builder per package (kept alive in watch mode so the
/// scanned program is reused).
class Builder {
  Builder(this.options) : _program = Program(PackageResolver.load(options.root));

  final BuildOptions options;
  Program _program;
  late NgxCompiler _compiler = _newCompiler();

  NgxCompiler _newCompiler() =>
      NgxCompiler(_program, ViewGenerator(_program, externalRuntimeStyles: options.externalRuntimeStyles));

  /// Previously generated files (to remove stale outputs).
  final Set<String> _generated = {};

  BuildStats build({Set<String>? changedPaths}) {
    final sw = Stopwatch()..start();
    final stats = BuildStats();
    if (changedPaths != null) {
      for (final p in changedPaths) {
        _compiler.invalidate(Uri.file(p));
      }
    } else {
      _program = Program(PackageResolver.load(options.root));
      _compiler = _newCompiler();
    }
    final result = CompileResult();
    final sources = Program.discoverSources(options.root, dirs: options.dirs);
    final produced = <String>{};
    // Sources with a generated library, by their discovered path: the
    // resolved library path may spell the same file differently (Windows
    // 8.3 short names, drive letter case), so stale outputs are detected
    // against the discovered path only.
    final producing = <String>{};
    for (final f in sources) {
      final lib = _program.load(f.absolute.uri);
      if (lib == null) continue;
      final file = _compiler.compileLibrary(lib, result);
      if (file == null) continue;
      stats.compiledLibraries++;
      produced.add(file.path);
      producing.add(f.path);
      final out = File(file.path);
      if (out.existsSync() && out.readAsStringSync() == file.content) {
        stats.unchangedFiles++;
      } else {
        out.writeAsStringSync(file.content);
        stats.writtenFiles++;
        stats.writtenPaths.add(file.path);
      }
    }
    // Remove generated files whose source no longer has annotations.
    for (final f in sources) {
      if (producing.contains(f.path)) continue;
      final gen = NgxCompiler.generatedPathFor(f.path);
      final g = File(gen);
      if (g.existsSync() && g.readAsStringSync().startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND.')) {
        g.deleteSync();
        stats.deletedFiles++;
        stats.deletedPaths.add(gen);
      }
    }
    _generated
      ..clear()
      ..addAll(produced);
    stats.diagnostics.addAll(result.diagnostics);
    for (final d in result.diagnostics) {
      if (d.isError) {
        stats.errors++;
      } else {
        stats.warnings++;
      }
      if (options.printDiagnostics) stderr.writeln(d);
    }
    stats
      ..scannedFiles = _program.libraries.length
      ..scannedBytes = _program.scannedBytes
      ..elapsed = sw.elapsed
      ..peakRssBytes = ProcessInfo.maxRss;
    return stats;
  }

  /// Rebuilds on file changes until the returned subscription is cancelled.
  StreamSubscription<FileSystemEvent> watch(void Function(BuildStats stats) onBuild) {
    final pending = <String>{};
    Timer? debounce;
    final streams = [
      for (final d in options.dirs)
        if (Directory('${options.root.path}/$d').existsSync())
          Directory('${options.root.path}/$d').watch(recursive: true),
    ];
    final merged = StreamGroupLite.merge(streams);
    return merged.listen((event) {
      final path = event.path;
      if (path.endsWith('.ngx.dart')) return;
      if (!(path.endsWith('.dart') || path.endsWith('.html') || path.endsWith('.css'))) return;
      pending.add(path);
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 50), () {
        final changed = Set<String>.of(pending);
        pending.clear();
        // Resource changes (templateUrl/styleUrls) invalidate their owners.
        final dartChanges = {for (final p in changed) if (p.endsWith('.dart')) p};
        onBuild(build(changedPaths: dartChanges.length == changed.length ? dartChanges : null));
      });
    });
  }
}

/// Tiny stream merger (avoids a dependency on package:async).
abstract final class StreamGroupLite {
  static Stream<T> merge<T>(List<Stream<T>> streams) {
    late StreamController<T> controller;
    final subs = <StreamSubscription<T>>[];
    controller = StreamController<T>(
      onListen: () {
        for (final s in streams) {
          subs.add(s.listen(controller.add, onError: controller.addError));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }
}
