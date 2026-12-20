// A fake `dartforge dev --protocol` for dartforge_compiler_test.dart: it
// speaks `dfdev/1` (see lib/src/cli/serve/dartforge_compiler.dart) and
// answers each compile as the file `fake_mode` of its working directory says:
//
//   ok        success; writes main.mjs and packages/app/greet.js;
//   error     refused, with a diagnostic in lib/greet.dart;
//   refuse    an `error` message;
//   crash     a panic on stderr, then exit 101;
//   protocol  (read at startup) announces another protocol.
//
// The arguments and the requests are recorded in `fake_log`.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final log = File('fake_log');
  void record(Object? value) => log.writeAsStringSync('${jsonEncode(value)}\n', mode: FileMode.append);
  String mode() => File('fake_mode').readAsStringSync().trim();
  void send(Map<String, Object?> message) => stdout.writeln(jsonEncode(message));

  record(args);
  final out = args[args.indexOf('-o') + 1];
  send({'t': 'hello', 'protocol': mode() == 'protocol' ? 'dfdev/9' : 'dfdev/1', 'compiler': '0.0.1'});
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final request = jsonDecode(line) as Map<String, Object?>;
    record(request);
    if (request['t'] == 'end') {
      send({'t': 'end'});
      break;
    }
    final id = request['id'];
    switch (mode()) {
      case 'error':
        final file = File('lib/greet.dart').absolute.path;
        send({
          't': 'compiled', 'id': id, 'success': false, 'changed': <String>[], 'removed': <String>[],
          'diagnostics': [
            {
              'severity': 'error', 'file': file, 'line': 1, 'column': 27, 'code': 'return_of_invalid_type',
              'message': 'Wrong type.', 'rendered': '$file:1:27: Error: Wrong type.\nString greet() => 1;\n   ^',
            },
          ],
        });
      case 'refuse':
        send({'t': 'error', 'id': id, 'message': 'no such request'});
      case 'crash':
        stderr.writeln('thread main panicked');
        await stderr.flush();
        exit(101);
      default:
        Directory('$out/packages/app').createSync(recursive: true);
        File('$out/main.mjs').writeAsStringSync("import './packages/app/greet.js';\n");
        File('$out/packages/app/greet.js').writeAsStringSync('// request $id\n');
        stdout.writeln('not a message');
        send({
          't': 'compiled', 'id': id, 'success': true, 'diagnostics': <Object>[], 'entry': 'main.mjs',
          'changed': id == 1 ? ['main.js', 'packages/app/greet.js'] : ['packages/app/greet.js'], 'removed': <String>[],
        });
    }
  }
  await stdout.flush();
}
