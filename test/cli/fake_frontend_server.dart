// A fake frontend_server for the tests of `ngx serve`'s DDC compiler
// (ddc_crash_test.dart): it speaks the stdin/stdout protocol of the SDK's
// frontend_server (see lib/src/cli/serve/frontend_server.dart) and answers
// each compile/recompile as the file `<output dir>/../fake_mode` says:
//
//   ok        one module, `web/main.dart`, whose code is the file `code`
//             next to the mode file (or `main()`), and no errors;
//   error     a CFE diagnostic at the location in the file `location`
//             next to the mode file, and the module of `ok` with 1 error
//             (DDC compiles erroneous code to throws);
//   crash     the diagnostic of `error` on stdout, then a DDC exception on
//             stderr, and exit 255 (as DDC of Dart 3.6 does on some invalid
//             generated code);
//
// and records the commands it received in `<output dir>/../fake_log`.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final dill = args.firstWhere((a) => a.startsWith('--output-dill=')).substring('--output-dill='.length);
  final dir = File(dill).parent.parent.path;
  final log = File('$dir/fake_log');
  String read(String name, String fallback) {
    final f = File('$dir/$name');
    return f.existsSync() ? f.readAsStringSync().trim() : fallback;
  }

  var n = 0;
  final lines = stdin.transform(utf8.decoder).transform(const LineSplitter());
  String? key;
  await for (final line in lines) {
    if (key != null) {
      // The invalidated URIs of a recompile, until its key.
      if (line == key) {
        key = null;
        await answer(dill, read, n++);
      }
      continue;
    }
    log.writeAsStringSync('${line.split(' ').first}\n', mode: FileMode.append);
    if (line.startsWith('compile ')) {
      await answer(dill, read, n++);
    } else if (line.startsWith('recompile ')) {
      key = line.split(' ').last;
    } else if (line == 'reject') {
      stdout.writeln('result r$n');
      stdout.writeln('r$n');
    } else if (line == 'quit') {
      await stdout.flush();
      exit(0);
    }
  }
}

Future<void> answer(String dill, String Function(String, String) read, int n) async {
  final mode = read('fake_mode', 'ok');
  final b = 'b$n';
  stdout.writeln('result $b');
  void output(int errors) {
    final code = utf8.encode(read('code', 'main()'));
    final out = '$dill.$n.dill';
    File('$out.sources').writeAsBytesSync(code);
    File('$out.json').writeAsStringSync(jsonEncode({
      '/web/main.dart.lib.js': {
        'code': [0, code.length],
      },
    }));
    File(out).writeAsStringSync('');
    stdout.writeln(b);
    stdout.writeln('$b $out $errors');
  }

  if (mode == 'ok') return output(0);
  stdout.writeln('${read('location', 'lib/a.dart:1:1')}: Error: Too many positional arguments: 0 allowed, but 1 found.');
  stdout.writeln('Try removing the extra positional arguments.');
  if (mode == 'error') return output(1);
  await stdout.flush();
  final file = read('location', 'lib/a.dart').split(':').first;
  stderr.writeln('Unhandled exception:');
  stderr.writeln('Unsupported operation: Unsupported invalid type InvalidType(<invalid>) (InvalidType). '
      'Encountered while compiling ${Uri.file(File(file).absolute.path)}, which contains the type: '
      'FunctionType(<invalid> Function()).');
  stderr.writeln('#0      ProgramCompiler._typeCompilationError (package:dev_compiler/src/kernel/compiler.dart:3442)');
  await stderr.flush();
  exit(255);
}
