import 'package:ngx_next/src/common/directives/ng_class.dart';
import 'package:ngx_next/src/common/directives/ng_style.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:test/test.dart';

import 'harness.dart';

class _ClassState {
  Object? ngClass;
  String? klass;
  bool bindClass = false;
}

/// `<div [class]="klass" [ngClass]="ngClass"></div>`
Future<(void Function(), String Function())> _ngClass(_ClassState s, {Map<String, String> attrs = const {}}) async {
  late DirectiveRef<NgClass> dirRef;
  final (app, doc, _) = await render((v) {
    final div = v.element('div', v.hostElement, attrs: attrs);
    dirRef = v.directive<NgClass>(v.nodeInjector(div), NgClass.new);
  }, (v) {
    final d = dirRef.instance;
    if (s.bindClass) v.bind(0, s.klass, (_) => d.klass = s.klass);
    v.bind(1, s.ngClass, (_) => d.ngClass = s.ngClass);
    dirRef.ngDoCheckHooks();
  });
  return (app.tick, () => doc.querySelector('div')!.attributes['class'] ?? '');
}

class _CapturingErrorHandler extends ErrorHandler {
  final List<Object> errors = <Object>[];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

class _StyleState {
  Map<String, Object?>? style;
}

/// `<div [ngStyle]="style"></div>`
Future<(void Function(), String Function())> _ngStyle(_StyleState s) async {
  late DirectiveRef<NgStyle> dirRef;
  final (app, doc, _) = await render((v) {
    final div = v.element('div', v.hostElement);
    dirRef = v.directive<NgStyle>(v.nodeInjector(div), NgStyle.new);
  }, (v) {
    v.bind(0, s.style, (_) => dirRef.instance.ngStyle = s.style);
    dirRef.ngDoCheckHooks();
  });
  return (app.tick, () => doc.querySelector('div')!.attributes['style'] ?? '');
}

void main() {
  group('NgClass', () {
    test('should clean up when the directive is destroyed', () async {
      final s = _ClassState()..ngClass = <Object?>['bar'];
      final (tick, cls) = await _ngClass(s);
      expect(cls(), 'bar');
      s.ngClass = <Object?>['baz'];
      tick();
      expect(cls(), 'baz');
    });

    group('expressions evaluating to objects', () {
      test('should add classes specified in an object literal', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = <String, Object?>{'foo': true, 'bar': false});
        expect(cls(), 'foo');
      });

      test('should add classes specified with keys that have spaces', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = <String, Object?>{'foo bar': true, 'baz': false});
        expect(cls(), 'foo bar');
      });

      test('should add and remove classes when the map is mutated', () async {
        final map = <String, Object?>{'foo': true, 'bar': false};
        final (tick, cls) = await _ngClass(_ClassState()..ngClass = map);
        expect(cls(), 'foo');
        map['bar'] = true;
        tick();
        expect(cls(), 'foo bar');
        map['baz'] = true;
        tick();
        expect(cls(), 'foo bar baz');
        map.remove('bar');
        tick();
        expect(cls(), 'foo baz');
      });

      test('should use JS truthiness for map values', () async {
        final map = <String, Object?>{'a': 1, 'b': 0, 'c': 'x', 'd': '', 'e': null, 'f': <Object?>[]};
        final (_, cls) = await _ngClass(_ClassState()..ngClass = map);
        expect(cls(), 'a c f');
      });

      test('should remove active classes when expression evaluates to null', () async {
        final s = _ClassState()..ngClass = <String, Object?>{'foo': true};
        final (tick, cls) = await _ngClass(s);
        expect(cls(), 'foo');
        s.ngClass = null;
        tick();
        expect(cls(), '');
        s.ngClass = <String, Object?>{'foo': false, 'bar': true};
        tick();
        expect(cls(), 'bar');
      });

      test('should allow multiple classes per expression', () async {
        final s = _ClassState()..ngClass = <String, Object?>{'bar baz': true, 'bar1 baz1': true};
        final (tick, cls) = await _ngClass(s);
        expect(cls(), 'bar baz bar1 baz1');
        s.ngClass = <String, Object?>{'bar baz': false, 'bar1 baz1': true};
        tick();
        expect(cls(), 'bar1 baz1');
      });

      test('should split by one or more spaces between classes', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = <String, Object?>{'foo bar     baz': true});
        expect(cls(), 'foo bar baz');
      });
    });

    group('expressions evaluating to lists and sets', () {
      test('should add classes specified in a list literal', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = <Object?>['foo', 'bar', 'foo-bar', 'fooBar']);
        expect(cls(), 'foo bar foo-bar fooBar');
      });

      test('should add and remove classes based on changes to the expression', () async {
        final list = <Object?>['foo'];
        final s = _ClassState()..ngClass = list;
        final (tick, cls) = await _ngClass(s);
        expect(cls(), 'foo');
        list.add('bar');
        tick();
        expect(cls(), 'foo bar');
        list[1] = 'baz';
        tick();
        expect(cls(), 'foo baz');
        list.remove('baz');
        tick();
        expect(cls(), 'foo');
      });

      test('should take initial classes into account when a reference changes', () async {
        final s = _ClassState()..ngClass = <Object?>['foo'];
        final (tick, cls) = await _ngClass(s, attrs: {'class': 'foo'});
        expect(cls(), 'foo');
        s.ngClass = <Object?>['bar'];
        tick();
        // Like Angular, a static class also listed in ngClass is removed
        // when ngClass stops listing it (no [class] binding here).
        expect(cls(), 'bar');
      });

      test('should ignore empty or blank class names', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = <Object?>['', '  ']);
        expect(cls(), '');
      });

      test('should trim blanks from class names', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = <Object?>[' foo ', ' bar ']);
        expect(cls(), 'foo bar');
      });

      test('should support sets', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = <String>{'foo', 'bar'});
        expect(cls(), 'foo bar');
      });

      test('should throw for non-string class names in dev mode', () async {
        // The error is thrown from change detection and reported to the
        // application's ErrorHandler.
        final handler = _CapturingErrorHandler();
        late DirectiveRef<NgClass> dirRef;
        await render((v) {
          final div = v.element('div', v.hostElement);
          dirRef = v.directive<NgClass>(v.nodeInjector(div), NgClass.new);
        }, (v) {
          v.bind(0, 1, (_) => dirRef.instance.ngClass = <Object?>[1]);
          dirRef.ngDoCheckHooks();
        }, [ValueProvider(ErrorHandler, handler)]);
        expect(handler.errors.map((e) => '$e'),
            contains(contains('NgClass can only toggle CSS classes expressed as strings, got 1')));
      }, skip: !ngDevModeEnabled ? 'dev mode only' : false);
    });

    group('expressions evaluating to strings', () {
      test('should add classes specified in a string literal', () async {
        final (_, cls) = await _ngClass(_ClassState()..ngClass = 'foo bar foo-bar fooBar');
        expect(cls(), 'foo bar foo-bar fooBar');
      });

      test('should update classes based on changes to the expression', () async {
        final s = _ClassState()..ngClass = 'foo';
        final (tick, cls) = await _ngClass(s);
        expect(cls(), 'foo');
        s.ngClass = 'foo bar';
        tick();
        expect(cls(), 'foo bar');
        s.ngClass = 'baz';
        tick();
        expect(cls(), 'baz');
      });

      test('should remove active classes when switching from string to null', () async {
        final s = _ClassState()..ngClass = 'foo';
        final (tick, cls) = await _ngClass(s);
        s.ngClass = null;
        tick();
        expect(cls(), '');
      });

      test('should take initial classes into account when switching from string to null', () async {
        final s = _ClassState()..ngClass = 'foo';
        final (tick, cls) = await _ngClass(s, attrs: {'class': 'foo'});
        s.ngClass = null;
        tick();
        expect(cls(), '');
      });

      test('should ignore empty and blank strings', () async {
        final s = _ClassState()..ngClass = '';
        final (tick, cls) = await _ngClass(s, attrs: {'class': 'foo'});
        expect(cls(), 'foo');
        s.ngClass = '  ';
        tick();
        expect(cls(), 'foo');
      });
    });

    group('cooperation with other class-changing constructs', () {
      test('should co-operate with the class attribute and [class] binding', () async {
        final s = _ClassState()
          ..ngClass = <String, Object?>{'bar': true}
          ..klass = 'init foo'
          ..bindClass = true;
        final (tick, cls) = await _ngClass(s);
        expect(cls(), 'init foo bar');
        s.ngClass = <String, Object?>{'bar': false};
        tick();
        expect(cls(), 'init foo');
        // [ngClass] entries are applied after [class] ones: the last wins.
        s.ngClass = <String, Object?>{'foo': false};
        tick();
        expect(cls(), 'init');
        s.ngClass = <String, Object?>{};
        tick();
        expect(cls(), 'init foo');
        s.klass = 'init';
        tick();
        expect(cls(), 'init');
      });

      test('should co-operate with the class attribute and binding to it', () async {
        final s = _ClassState()
          ..ngClass = <String, Object?>{'small': true}
          ..klass = 'foo'
          ..bindClass = true;
        final (tick, cls) = await _ngClass(s);
        expect(cls(), 'foo small');
        s.klass = 'bar';
        tick();
        expect(cls(), 'small bar');
      });
    });
  });

  group('NgStyle', () {
    test('should add styles specified in an object literal', () async {
      final (_, style) = await _ngStyle(_StyleState()..style = <String, Object?>{'max-width': '40px'});
      expect(style(), 'max-width: 40px;');
    });

    test('should add and change styles specified in an object expression', () async {
      final s = _StyleState()..style = <String, Object?>{'max-width': '40px'};
      final (tick, style) = await _ngStyle(s);
      s.style = <String, Object?>{'max-width': '30%'};
      tick();
      expect(style(), 'max-width: 30%;');
    });

    test('should add and remove styles specified using style.unit notation', () async {
      final s = _StyleState()..style = <String, Object?>{'max-width.px': 40};
      final (tick, style) = await _ngStyle(s);
      expect(style(), 'max-width: 40px;');
      s.style = <String, Object?>{'max-width.em': 40};
      tick();
      expect(style(), 'max-width: 40em;');
    });

    test('should update styles using style.unit notation when value changes', () async {
      final map = <String, Object?>{'max-width.px': 40};
      final (tick, style) = await _ngStyle(_StyleState()..style = map);
      map['max-width.px'] = 30;
      tick();
      expect(style(), 'max-width: 30px;');
    });

    test('should format numbers with JS semantics', () async {
      final (_, style) = await _ngStyle(_StyleState()..style = <String, Object?>{'width.px': 10.0, 'opacity': 0.5});
      expect(style(), 'width: 10px; opacity: 0.5;');
    });

    test('should remove styles when deleting a key in an object expression', () async {
      final map = <String, Object?>{'max-width': '40px'};
      final (tick, style) = await _ngStyle(_StyleState()..style = map);
      map.remove('max-width');
      tick();
      expect(style(), '');
    });

    test('should remove styles whose value becomes null', () async {
      final map = <String, Object?>{'max-width': '40px', 'font-size': '12px'};
      final (tick, style) = await _ngStyle(_StyleState()..style = map);
      map['max-width'] = null;
      tick();
      expect(style(), 'font-size: 12px;');
    });

    test('should remove all styles when the expression becomes null', () async {
      final s = _StyleState()..style = <String, Object?>{'max-width': '40px', 'font-size': '12px'};
      final (tick, style) = await _ngStyle(s);
      s.style = null;
      tick();
      expect(style(), '');
    });

    test('should co-operate with the style attribute', () async {
      final s = _StyleState()..style = <String, Object?>{'max-width': '40px'};
      late DirectiveRef<NgStyle> dirRef;
      final (app, doc, _) = await render((v) {
        final div = v.element('div', v.hostElement, attrs: {'style': 'font-size: 12px;'});
        dirRef = v.directive<NgStyle>(v.nodeInjector(div), NgStyle.new);
      }, (v) {
        v.bind(0, s.style, (_) => dirRef.instance.ngStyle = s.style);
        dirRef.ngDoCheckHooks();
      });
      expect(doc.querySelector('div')!.attributes['style'], 'font-size: 12px; max-width: 40px;');
      s.style = null;
      app.tick();
      expect(doc.querySelector('div')!.attributes['style'], 'font-size: 12px;');
    });

    test('should support camelCase style names', () async {
      final (_, style) = await _ngStyle(_StyleState()..style = <String, Object?>{'fontSize': '12px'});
      expect(style(), 'font-size: 12px;');
    });
  });
}
