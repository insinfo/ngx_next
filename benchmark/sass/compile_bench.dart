// Times the Sass port compiling one stylesheet (e.g. Bootstrap 5's
// `scss/bootstrap.scss`), cold (first compile in the process) and warm.
//
//   dart run benchmark/sass/compile_bench.dart <file.scss> [--load-path <dir>]
//       [--runs 10] [--style expanded|compressed] [--async]
//
// For AOT: `dart compile exe benchmark/sass/compile_bench.dart -o <exe>`.
import 'dart:io';

import 'package:ngx_next/src/sass/sass.dart';

Future<void> main(List<String> args) async {
  String? file;
  var loadPaths = <String>[];
  var runs = 10;
  var style = OutputStyle.expanded;
  var useAsync = false;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--load-path':
        loadPaths.add(args[++i]);
      case '--runs':
        runs = int.parse(args[++i]);
      case '--style':
        style = OutputStyle.values.byName(args[++i]);
      case '--async':
        useAsync = true;
      default:
        file = args[i];
    }
  }
  if (file == null) {
    stderr.writeln('Usage: compile_bench.dart <file.scss> [--load-path <dir>] '
        '[--runs 10] [--style expanded|compressed] [--async]');
    exit(64);
  }

  var times = <int>[];
  var length = 0;
  for (var i = 0; i < runs; i++) {
    var watch = Stopwatch()..start();
    var result = useAsync
        ? await compileToResultAsync(file,
            loadPaths: loadPaths, style: style, logger: Logger.quiet)
        : compileToResult(file,
            loadPaths: loadPaths, style: style, logger: Logger.quiet);
    watch.stop();
    length = result.css.length;
    times.add(watch.elapsedMicroseconds);
  }
  String ms(int us) => (us / 1000).toStringAsFixed(1);
  var warm = times.skip(1).toList()..sort();
  print('$file (${style.name}, ${useAsync ? 'async' : 'sync'}): '
      '$length bytes of CSS');
  print('  first: ${ms(times.first)} ms');
  if (warm.isNotEmpty) {
    print('  warm (${warm.length} runs): min ${ms(warm.first)} ms, '
        'median ${ms(warm[warm.length ~/ 2])} ms');
  }
}
