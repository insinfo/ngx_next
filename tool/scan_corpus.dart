// Scans a corpus of real-world Dart files with the ngx_next Dart scanner and
// reports throughput and error statistics.
//
// Usage:
//   dart run tool/scan_corpus.dart [--repeat=N] [--samples=N] [dir...]
//
// Without directories, scans the Dart SDK's lib/ (and pkg/ if present) plus
// ~/.pub-cache/hosted/pub.dev.
import 'dart:io';

import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';

void main(List<String> args) {
  var repeat = 3;
  var samples = 25;
  final dirs = <String>[];
  for (final a in args) {
    if (a.startsWith('--repeat=')) {
      repeat = int.parse(a.substring(9));
    } else if (a.startsWith('--samples=')) {
      samples = int.parse(a.substring(10));
    } else {
      dirs.add(a);
    }
  }
  if (dirs.isEmpty) {
    final sdk = File(Platform.resolvedExecutable).parent.parent.path;
    for (final d in ['$sdk/lib', '$sdk/pkg']) {
      if (Directory(d).existsSync()) dirs.add(d);
    }
    final home = Platform.environment['HOME'] ?? '';
    final pub = '$home/.pub-cache/hosted/pub.dev';
    if (Directory(pub).existsSync()) dirs.add(pub);
  }

  final paths = <String>[];
  final sources = <String>[];
  var bytes = 0;
  for (final d in dirs) {
    for (final e
        in Directory(d).listSync(recursive: true, followLinks: false)) {
      if (e is File && e.path.endsWith('.dart')) {
        String text;
        try {
          text = e.readAsStringSync();
        } on FileSystemException {
          continue;
        } on FormatException {
          continue; // not UTF-8
        }
        paths.add(e.path);
        sources.add(text);
        bytes += text.length;
      }
    }
  }
  final mb = bytes / (1024 * 1024);
  stdout.writeln('Corpus: ${dirs.join(', ')}');
  stdout.writeln('Files: ${paths.length}, ${mb.toStringAsFixed(1)} MB '
      '(UTF-16 code units)');

  // Warm-up + timed runs.
  var classes = 0, annotated = 0, prefilterHits = 0;
  final errorFiles = <int, List<DartScanError>>{};
  var best = Duration(days: 1);
  for (var r = 0; r < repeat; r++) {
    classes = 0;
    annotated = 0;
    errorFiles.clear();
    final sw = Stopwatch()..start();
    for (var i = 0; i < sources.length; i++) {
      final lib = scanDartLibrary(sources[i], uri: paths[i]);
      classes += lib.classes.length;
      for (final c in lib.classes) {
        if (c.annotations.isNotEmpty) annotated++;
      }
      if (lib.errors.isNotEmpty) errorFiles[i] = lib.errors;
    }
    sw.stop();
    if (sw.elapsed < best) best = sw.elapsed;
    stdout.writeln('  run ${r + 1}: ${sw.elapsedMilliseconds} ms');
  }
  final pf = Stopwatch()..start();
  for (final s in sources) {
    if (mightContainAngularAnnotations(s)) prefilterHits++;
  }
  pf.stop();

  final secs = best.inMicroseconds / 1e6;
  stdout.writeln('Best: ${best.inMilliseconds} ms  '
      '${(paths.length / secs).toStringAsFixed(0)} files/s  '
      '${(mb / secs).toStringAsFixed(1)} MB/s');
  stdout.writeln('Pre-filter: ${pf.elapsedMilliseconds} ms, '
      '$prefilterHits files might contain Angular annotations');
  stdout.writeln('Classes: $classes ($annotated annotated)');
  stdout.writeln('Max RSS: '
      '${(ProcessInfo.maxRss / (1024 * 1024)).toStringAsFixed(0)} MB');
  final totalErrors = errorFiles.values.fold<int>(0, (a, b) => a + b.length);
  stdout.writeln('Files with scan errors: ${errorFiles.length} '
      '($totalErrors errors)');
  var shown = 0;
  for (final entry in errorFiles.entries) {
    if (shown++ >= samples) break;
    final src = sources[entry.key];
    final e = entry.value.first;
    final line = '\n'.allMatches(src.substring(0, e.offset)).length + 1;
    final ls = src.lastIndexOf('\n', e.offset > 0 ? e.offset - 1 : 0) + 1;
    var le = src.indexOf('\n', e.offset);
    if (le < 0) le = src.length;
    stdout.writeln('  ${paths[entry.key]}:$line: ${e.message} '
        '(${entry.value.length} total)');
    stdout.writeln('      ${src.substring(ls, le).trim()}');
  }
}
