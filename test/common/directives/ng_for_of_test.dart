import 'package:ngx_next/src/common/differs/iterable_differs.dart';
import 'package:ngx_next/src/common/directives/ng_for_of.dart';
import 'package:ngx_next/src/core/view/control_flow.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart';

import 'harness.dart';

typedef _Ctx = NgForOfContext<Object?, List<Object?>>;

class _State {
  List<Object?>? items = <Object?>[1, 2];
  TrackByFunction<Object?>? trackBy;
  bool bindTemplate = false;
  late TemplateRef<Object?> altTemplate;
}

/// `<ul><li *ngFor="let item of items; let i = index; ...">{{i}}:{{item}}|flags</li></ul>`
Future<(void Function(), String Function(), SDocument)> _setup(_State s) async {
  late DirectiveRef<NgForOf<Object?, List<Object?>>> dirRef;
  final (app, doc, _) = await render((v) {
    final ul = v.element('ul', v.hostElement);
    final host = v.template<_Ctx>(
      ul,
      (decl, ctx) => TplView<_Ctx>(decl, ctx, (t) {
        t.nodes['t'] = t.text('', t.element('li', null));
      }, (t) {
        final c = t.context;
        final flags = [
          if (c.first) 'first',
          if (c.last) 'last',
          if (c.even) 'even',
          if (c.odd) 'odd',
        ].join(',');
        t.bindText(0, t.nodes['t']!, '${c.index}/${c.count}:${c.$implicit}[$flags]');
      }),
    );
    final alt = v.template<_Ctx>(
      v.hostElement,
      (decl, ctx) => TplView<_Ctx>(decl, ctx, (t) {
        t.nodes['t'] = t.text('', t.element('p', null));
      }, (t) => t.bindText(0, t.nodes['t']!, '${t.context.$implicit}')),
    );
    s.altTemplate = alt.templateRef;
    dirRef = v.directive<NgForOf<Object?, List<Object?>>>(host.injector, NgForOf<Object?, List<Object?>>.new);
  }, (v) {
    final d = dirRef.instance;
    v.bind(0, s.items, (_) => d.ngForOf = s.items);
    if (s.trackBy != null) v.bind(1, s.trackBy, (_) => d.ngForTrackBy = s.trackBy);
    if (s.bindTemplate) v.bind(2, s.altTemplate, (_) => d.ngForTemplate = s.altTemplate);
    dirRef.ngDoCheckHooks();
  });
  return (app.tick, () => html(doc), doc);
}

String _lis(List<String> items) => '<ul>${items.map((i) => '<li>$i</li>').join()}</ul>';

void main() {
  group('ngFor', () {
    test('should reflect initial elements', () async {
      final s = _State();
      final (_, out, _) = await _setup(s);
      expect(out(), _lis(['0/2:1[first,even]', '1/2:2[last,odd]']));
    });

    test('should reflect added elements', () async {
      final s = _State();
      final (tick, out, _) = await _setup(s);
      s.items!.add(3);
      tick();
      expect(out(), _lis(['0/3:1[first,even]', '1/3:2[odd]', '2/3:3[last,even]']));
    });

    test('should reflect removed elements', () async {
      final s = _State();
      final (tick, out, _) = await _setup(s);
      s.items!.removeAt(1);
      tick();
      expect(out(), _lis(['0/1:1[first,last,even]']));
    });

    test('should reflect moved elements and keep their DOM nodes', () async {
      final s = _State()..items = <Object?>['a', 'b', 'c'];
      final (tick, out, doc) = await _setup(s);
      final liA = doc.querySelectorAll('li').first;
      s.items = <Object?>['c', 'b', 'a'];
      tick();
      expect(out(), _lis(['0/3:c[first,even]', '1/3:b[odd]', '2/3:a[last,even]']));
      expect(identical(doc.querySelectorAll('li')[2], liA), isTrue);
    });

    test('should reflect a mix of all changes (additions/removals/moves)', () async {
      final s = _State()..items = <Object?>[0, 1, 2, 3, 4, 5];
      final (tick, out, _) = await _setup(s);
      s.items = <Object?>[6, 2, 7, 0, 4, 8];
      tick();
      expect(out(), _lis(['0/6:6[first,even]', '1/6:2[odd]', '2/6:7[even]', '3/6:0[odd]', '4/6:4[even]', '5/6:8[last,odd]']));
    });

    test('should iterate over an array of objects', () async {
      final s = _State()..items = <Object?>[<String, String>{'name': 'misko'}, <String, String>{'name': 'shyam'}];
      final (tick, out, _) = await _setup(s);
      expect(out(), _lis(['0/2:{name: misko}[first,even]', '1/2:{name: shyam}[last,odd]']));
      s.items = <Object?>[<String, String>{'name': 'adam'}];
      tick();
      expect(out(), _lis(['0/1:{name: adam}[first,last,even]']));
    });

    test('should gracefully handle nulls', () async {
      final s = _State()..items = null;
      final (tick, out, _) = await _setup(s);
      expect(out(), '<ul></ul>');
      s.items = <Object?>[1];
      tick();
      expect(out(), _lis(['0/1:1[first,last,even]']));
      s.items = null;
      tick();
      expect(out(), '<ul></ul>');
    });

    test('should support duplicates and NaN', () async {
      final s = _State()..items = <Object?>['a', 'a', double.nan, double.nan];
      final (tick, out, _) = await _setup(s);
      expect(out(), _lis(['0/4:a[first,even]', '1/4:a[odd]', '2/4:NaN[even]', '3/4:NaN[last,odd]']));
      s.items = <Object?>[double.nan, 'a'];
      tick();
      expect(out(), _lis(['0/2:NaN[first,even]', '1/2:a[last,odd]']));
    });

    test('should use a custom template (ngForTemplate)', () async {
      final s = _State()
        ..items = <Object?>['x', 'y']
        ..bindTemplate = true;
      final (_, out, _) = await _setup(s);
      // Views of the custom template are inserted at the ngFor location.
      expect(out(), '<ul><p>x</p><p>y</p></ul>');
    });

    group('trackBy', () {
      test('should not replace tracked items', () async {
        final s = _State()
          ..items = <Object?>[<String, int>{'id': 1}, <String, int>{'id': 2}]
          ..trackBy = (int i, Object? item) => (item as Map<String, int>)['id'];
        final (tick, out, doc) = await _setup(s);
        final first = doc.querySelectorAll('li').first;
        s.items = <Object?>[<String, int>{'id': 1}, <String, int>{'id': 3}];
        tick();
        expect(identical(doc.querySelectorAll('li').first, first), isTrue);
        // The identity change updates $implicit of the kept view.
        expect(out(), _lis(['0/2:{id: 1}[first,even]', '1/2:{id: 3}[last,odd]']));
      });

      test('should update implicit local variable on view (identity change)', () async {
        final s = _State()
          ..items = <Object?>[<String, String>{'id': 'a', 'color': 'blue'}]
          ..trackBy = (int i, Object? item) => (item as Map<String, String>)['id'];
        final (tick, out, _) = await _setup(s);
        expect(out(), _lis(['0/1:{id: a, color: blue}[first,last,even]']));
        s.items = <Object?>[<String, String>{'id': 'a', 'color': 'red'}];
        tick();
        expect(out(), _lis(['0/1:{id: a, color: red}[first,last,even]']));
      });

      test('should move items around and keep them updated', () async {
        final s = _State()
          ..items = <Object?>[<String, String>{'id': 'a'}, <String, String>{'id': 'b'}]
          ..trackBy = (int i, Object? item) => (item as Map<String, String>)['id'];
        final (tick, out, doc) = await _setup(s);
        final liA = doc.querySelectorAll('li').first;
        s.items = <Object?>[<String, String>{'id': 'b'}, <String, String>{'id': 'a'}];
        tick();
        expect(out(), _lis(['0/2:{id: b}[first,even]', '1/2:{id: a}[last,odd]']));
        expect(identical(doc.querySelectorAll('li')[1], liA), isTrue);
      });

      test('should track by index', () async {
        final s = _State()
          ..items = <Object?>['a', 'b']
          ..trackBy = (int i, Object? item) => i;
        final (tick, out, doc) = await _setup(s);
        final lis = doc.querySelectorAll('li');
        s.items = <Object?>['c', 'd'];
        tick();
        expect(out(), _lis(['0/2:c[first,even]', '1/2:d[last,odd]']));
        expect(identical(doc.querySelectorAll('li')[0], lis[0]), isTrue);
        expect(identical(doc.querySelectorAll('li')[1], lis[1]), isTrue);
      });
    });

    test('NgForOfContext flags', () {
      final c = NgForOfContext<int, List<int>>(1, const [1, 2, 3], 0, 3);
      expect([c.first, c.last, c.even, c.odd], [true, false, true, false]);
      c.index = 2;
      expect([c.first, c.last, c.even, c.odd], [false, true, true, false]);
      c.index = 1;
      expect([c.first, c.last, c.even, c.odd], [false, false, false, true]);
    });

    test('NgFor is an alias of NgForOf', () {
      expect(NgFor<int, List<int>>, NgForOf<int, List<int>>);
    });
  });
}
