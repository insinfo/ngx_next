// The generated code is in another library than the class: it cannot name the
// private members, which are reported (NGX0003) where they are used.
import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

/// The diagnostics of [source]: their code, the private member their message
/// names and the source they point to.
List<String> _check(String source) {
  final dir = setUpPackage({'lib/a.dart': "import 'package:ngx_next/core.dart';\n$source"});
  addTearDown(() => dir.deleteSync(recursive: true));
  final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  return [
    for (final d in stats.diagnostics)
      '${d.code} ${RegExp(r"'(_\w+)'").firstMatch(d.message)?.group(1)} '
          '${(d.fileText ?? d.library.source).substring(d.offset, d.end).split('\n').last}'
  ];
}

String _template(String template, {String members = ''}) => '''
class Store {
  final _secret = 1;
}

@Component(selector: 'app-root', template: r"""$template""")
class App {
  String _title = '';
  Store store = Store();
  Store? maybe;
  void _save() {}
  List<int> items = [];
  void Function()? callback;
  $members
}
''';

void main() {
  test('in templates', () {
    const reads = {
      '{{ _title }}': '_title',
      '{{ this._title }}': '_title',
      '<p [title]="_title"></p>': '_title',
      '<p (click)="_save()"></p>': '_save',
      '<p (click)="_title = 1"></p>': '_title',
      '<p [title]="_save"></p>': '_save',
      '{{ store._secret }}': '_secret',
      '{{ maybe?._secret }}': '_secret',
      '@if (_title) { a }': '_title',
      '@if (_title; as t) { {{ t }} }': '_title',
      '@for (i of items; track _title) { a }': '_title',
      '@let a = _title; {{ a }}': '_title',
    };
    for (final MapEntry(key: template, value: name) in reads.entries) {
      expect(_check(_template(template)), ['NGX0003 $name $name'], reason: template);
    }
  });

  test('not the locals of templates', () {
    expect(_check(_template('@for (_i of items; track _i) { {{ _i }} } <p #_ref>{{ _ref }}</p> @let _l = 1; {{ _l }}')),
        isEmpty);
  });

  test('in host bindings', () {
    expect(_check('''
@Directive(selector: '[a]', host: {'[title]': '_title', '(click)': '_save()'})
class A {
  final _title = '';
  void _save() {}
}
'''), unorderedEquals(['NGX0003 _title class A', 'NGX0003 _save class A']));
  });

  test('annotated', () {
    expect(_check('''
@Directive(selector: '[a]', inputs: ['_listed: listed'], outputs: ['_gone'])
class A {
  final _listed = '';
  final _gone = EventEmitter<int>();
  @Input('in')
  String _in = '';
  @Output('out')
  final _out = EventEmitter<int>();
  @HostBinding('title')
  String get _title => '';
  @HostListener('click')
  void _click() {}
}
'''), unorderedEquals([
      "NGX0003 _listed ['_listed: listed']",
      "NGX0003 _gone ['_gone']",
      "NGX0003 _in @Input('in')",
      "NGX0003 _out @Output('out')",
      "NGX0003 _title @HostBinding('title')",
      "NGX0003 _click @HostListener('click')",
    ]));
  });
}
