// Incremental rebuild worker of build_bench.dart: what `ngx watch` does
// after a file changes (one Builder kept alive, `build(changedPaths:)`).
//
//   incremental_worker <app dir> <component count> <edits>
//
// Prints one JSON object: the initial in-process build time, the rebuild
// times after template edits of a leaf component, after Dart-only edits of
// a component class, after a comment edit and after an API edit (a new
// public declaration) of the shared pipes library (imported by every
// component), and the peak RSS of the process.
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';

import 'synthetic_app.dart';

void main(List<String> args) {
  final dir = Directory(args[0]);
  final count = int.parse(args[1]);
  final edits = int.parse(args[2]);
  final builder = Builder(BuildOptions(root: dir, printDiagnostics: false));

  final initial = builder.build();
  _check(initial, 'initial build');

  final leaf = File(dartComponentPath(dir, count - 1));
  final templateEdits = <int>[];
  for (var k = 0; k < edits; k++) {
    _edit(leaf, '<footer>', '<footer><i>edit $k</i>');
    final stats = builder.build(changedPaths: {leaf.path});
    _check(stats, 'template edit');
    if (stats.writtenFiles != 1) throw StateError('template edit wrote ${stats.writtenFiles} files');
    templateEdits.add(stats.elapsed.inMicroseconds);
  }

  final middle = File(dartComponentPath(dir, count ~/ 2));
  final classEdits = <int>[];
  for (var k = 0; k < edits; k++) {
    _edit(middle, '  void toggle()', '  int edit$k() => $k;\n\n  void toggle()');
    final stats = builder.build(changedPaths: {middle.path});
    _check(stats, 'class edit');
    classEdits.add(stats.elapsed.inMicroseconds);
  }

  final pipes = File('${dir.path}/lib/shared/pipes.dart');
  final sharedEdits = <int>[];
  for (var k = 0; k < edits; k++) {
    _edit(pipes, "@Pipe('shout')", "// edit $k\n@Pipe('shout')");
    final stats = builder.build(changedPaths: {pipes.path});
    _check(stats, 'shared library edit');
    sharedEdits.add(stats.elapsed.inMicroseconds);
  }

  // An edit of the shared library's API (a new public declaration): every
  // library importing it must be recompiled.
  final apiEdits = <int>[];
  for (var k = 0; k < edits; k++) {
    _edit(pipes, "@Pipe('shout')", "const int sharedVersion$k = $k;\n\n@Pipe('shout')");
    final stats = builder.build(changedPaths: {pipes.path});
    _check(stats, 'shared library API edit');
    if (stats.recompiledPaths.length < count) {
      throw StateError('shared library API edit recompiled ${stats.recompiledPaths.length} libraries');
    }
    apiEdits.add(stats.elapsed.inMicroseconds);
  }

  stdout.writeln(jsonEncode({
    'initialMicros': initial.elapsed.inMicroseconds,
    'templateEditMicros': templateEdits,
    'classEditMicros': classEdits,
    'sharedEditMicros': sharedEdits,
    'sharedApiEditMicros': apiEdits,
    'peakRssBytes': ProcessInfo.maxRss,
  }));
}

void _edit(File file, String from, String to) {
  final source = file.readAsStringSync();
  final i = source.indexOf(from);
  if (i < 0) throw StateError('"$from" not found in ${file.path}');
  file.writeAsStringSync(source.replaceRange(i, i + from.length, to));
}

void _check(BuildStats stats, String what) {
  if (stats.errors > 0) {
    throw StateError('$what: ${stats.errors} errors\n${stats.diagnostics.join('\n')}');
  }
}
