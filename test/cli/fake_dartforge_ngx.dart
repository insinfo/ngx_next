// A fake `dartforge ngx <root> --protocol --partial` for
// dartforge_ngx_build_step_test.dart: it speaks `dfdev/1` as DartForge's
// template generator does, and answers as the file `fake_ngx_mode` of the
// package says:
//
//   ok        hello with the `warnings` feature; writes lib/a.ngx.dart, with
//             the warnings when asked;
//   old       hello without features, so that no warnings are asked;
//   refused   refuses lib/b.dart (`refused`);
//   missing   no generator: an error on stderr and exit 2, before the hello;
//   protocol  announces another protocol;
//   crash     exits at the second request.
//
// The arguments and the requests are recorded in `fake_ngx_log`.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final root = args[args.indexOf('ngx') + 1];
  final log = File('$root/fake_ngx_log');
  void record(Object? value) => log.writeAsStringSync('${jsonEncode(value)}\n', mode: FileMode.append);
  final mode = File('$root/fake_ngx_mode').readAsStringSync().trim();
  void send(Map<String, Object?> message) => stdout.writeln(jsonEncode(message));

  record(args);
  if (mode == 'missing') {
    stderr.writeln('dartforge: unknown command "ngx"');
    exit(2);
  }
  send({
    't': 'hello',
    'protocol': mode == 'protocol' ? 'dfdev/9' : 'dfdev/1',
    'compiler': '0.0.2',
    'input': root,
    'output': root,
    if (mode != 'old') 'features': ['warnings'],
  });
  var requests = 0;
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final request = jsonDecode(line) as Map<String, Object?>;
    record(request);
    if (request['t'] == 'end') {
      send({'t': 'end'});
      break;
    }
    if (++requests == 2 && mode == 'crash') {
      stderr.writeln('thread main panicked');
      await stderr.flush();
      exit(101);
    }
    File('$root/lib/a.ngx.dart').writeAsStringSync('// request ${request['id']}\n');
    final file = File('$root/lib/a.dart').absolute.path;
    send({
      't': 'compiled',
      'id': request['id'],
      'success': true,
      'diagnostics': <Object>[],
      'changed': ['lib/a.ngx.dart'],
      'removed': <String>[],
      'refused': mode == 'refused' ? ['lib/b.dart'] : <String>[],
      'entry': null,
      if (request['warnings'] == true)
        'warnings': [
          {
            'severity': 'warning', 'file': file, 'line': 3, 'column': 5, 'code': 'NG8113',
            'message': 'Unused import.', 'library': file,
            'rendered': '$file:3:5: warning NG8113: Unused import.\n  imports: [A],\n    ^',
          },
        ],
    });
  }
}
