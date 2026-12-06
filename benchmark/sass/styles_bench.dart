// Cost of Sass component styles in `ngx build` / `ngx watch`: the synthetic
// app of benchmark/compiler (N components) with each component styled by a
// `.css` styleUrl or by a `.scss` styleUrl using a shared partial (variables
// and a mixin; the same CSS once compiled), built in process by one Builder:
//
// * cold: the first build (a fresh Builder, no build cache; Sass compiles
//   every stylesheet);
// * no-op: a build in a new Builder (a new `ngx build` process) with the
//   build cache: nothing changed, nothing is compiled;
// * no-op --no-cache: a build in a new Builder without the build cache
//   (everything compiled again, Sass included);
// * component stylesheet edit: one component's stylesheet changed;
// * class edit: a Dart-only edit of one component (its stylesheet is reused);
// * shared partial edit: `_theme.scss` changed, every component recompiled.
//
//   dart run benchmark/sass/styles_bench.dart [--sizes 100,1000] [--edits 5]
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';

import '../compiler/synthetic_app.dart';

void main(List<String> args) {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final sizes = (option('--sizes') ?? '100,1000').split(',').map(int.parse).toList();
  final edits = int.parse(option('--edits') ?? '5');
  final root = Directory.fromUri(Platform.script.resolve('../../'));
  final work = Directory.systemTemp.createTempSync('ngx_styles_bench_');
  String ms(num micros) => '${(micros / 1000).toStringAsFixed(1)} ms';
  int median(List<int> xs) => (xs.toList()..sort())[xs.length ~/ 2];
  try {
    // Warm up the VM (JIT) on a small app so the first measured flavor is
    // not penalized.
    for (final flavor in StyleFlavor.values) {
      final warm = Directory('${work.path}/warm_${flavor.name}')..createSync();
      writeDartApp(warm, 30, root, styles: flavor);
      Builder(BuildOptions(root: warm, printDiagnostics: false)).build();
    }
    stdout.writeln('Sass component styles benchmark (Dart ${Platform.version.split(' ').first}, JIT, in process)');
    for (final size in sizes) {
      stdout.writeln('\n$size components');
      for (final flavor in [StyleFlavor.css, StyleFlavor.scss]) {
        final app = Directory('${work.path}/app_${size}_${flavor.name}')..createSync();
        writeDartApp(app, size, root, styles: flavor);
        final builder = Builder(BuildOptions(root: app, printDiagnostics: false));
        final cold = builder.build();
        if (cold.errors > 0) throw StateError('${cold.diagnostics.take(5)}');
        final noop = Builder(BuildOptions(root: app, printDiagnostics: false)).build();
        if (noop.recompiledPaths.isNotEmpty) throw StateError('no-op build recompiled ${noop.recompiledPaths}');
        final noCache = Builder(BuildOptions(root: app, printDiagnostics: false, useCache: false)).build();
        final ext = flavor == StyleFlavor.css ? 'css' : 'scss';

        final leafStyle = File(dartComponentPath(app, size - 1).replaceFirst(RegExp(r'\.dart$'), '.$ext'));
        final styleEdits = <int>[];
        for (var k = 0; k < edits; k++) {
          leafStyle.writeAsStringSync('${leafStyle.readAsStringSync()}\n.edit$k { order: $k; }\n');
          final stats = builder.build(changedPaths: {leafStyle.path});
          if (stats.recompiledPaths.length != 1) throw StateError('style edit recompiled ${stats.recompiledPaths}');
          styleEdits.add(stats.elapsed.inMicroseconds);
        }

        final middle = File(dartComponentPath(app, size ~/ 2));
        final classEdits = <int>[];
        for (var k = 0; k < edits; k++) {
          final src = middle.readAsStringSync();
          middle.writeAsStringSync(src.replaceFirst('  void toggle()', '  int edit$k() => $k;\n\n  void toggle()'));
          classEdits.add(builder.build(changedPaths: {middle.path}).elapsed.inMicroseconds);
        }

        var shared = '';
        if (flavor == StyleFlavor.scss) {
          final theme = File('${app.path}/lib/shared/_theme.scss');
          final sharedEdits = <int>[];
          for (var k = 0; k < edits; k++) {
            theme.writeAsStringSync(theme.readAsStringSync().replaceFirst(RegExp(r'\$border: [^;]+;'), '\$border: #c$k$k;'));
            final stats = builder.build(changedPaths: {theme.path});
            if (stats.recompiledPaths.length != size) throw StateError('partial edit recompiled ${stats.recompiledPaths.length}');
            sharedEdits.add(stats.elapsed.inMicroseconds);
          }
          shared = ', shared partial edit ${ms(median(sharedEdits))}';
        }
        stdout.writeln('  ${flavor.name.padRight(4)}  cold ${ms(cold.elapsed.inMicroseconds).padLeft(9)}, '
            'no-op ${ms(noop.elapsed.inMicroseconds).padLeft(8)}, '
            'no-op --no-cache ${ms(noCache.elapsed.inMicroseconds).padLeft(9)}, '
            'stylesheet edit ${ms(median(styleEdits))}, class edit ${ms(median(classEdits))}$shared '
            '(median of $edits)');
      }
    }
  } finally {
    work.deleteSync(recursive: true);
  }
}
