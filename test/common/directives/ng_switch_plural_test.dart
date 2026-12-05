import 'package:ngx_next/src/common/directives/ng_plural.dart';
import 'package:ngx_next/src/common/directives/ng_switch.dart';
import 'package:ngx_next/src/common/errors.dart';
import 'package:ngx_next/src/common/i18n/locale_data.dart';
import 'package:ngx_next/src/common/locales/fr.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:test/test.dart';

import 'harness.dart';

class _SwitchState {
  Object? value;
  List<Object?> cases = <Object?>[];
}

/// ```html
/// <ul [ngSwitch]="value">
///   <li *ngSwitchCase="cases[0]">when0</li> ...
///   <li *ngSwitchDefault>default</li> (for each `defaults`)
/// </ul>
/// ```
Future<(void Function(), String Function())> _ngSwitch(_SwitchState s, {int defaults = 0}) async {
  late DirectiveRef<NgSwitch> switchRef;
  final caseRefs = <DirectiveRef<NgSwitchCase>>[];
  final (app, doc, _) = await render((v) {
    final ul = v.element('ul', v.hostElement);
    final ulInjector = v.nodeInjector(ul);
    switchRef = v.directive<NgSwitch>(ulInjector, NgSwitch.new);
    for (var i = 0; i < s.cases.length; i++) {
      final host = v.template<Object?>(
          ul, (decl, ctx) => TplView<Object?>(decl, ctx, (t) => t.text('when$i', t.element('li', null))),
          parentInjector: ulInjector);
      caseRefs.add(v.directive<NgSwitchCase>(host.injector, NgSwitchCase.new));
    }
    for (var i = 0; i < defaults; i++) {
      final host = v.template<Object?>(
          ul, (decl, ctx) => TplView<Object?>(decl, ctx, (t) => t.text('default$i', t.element('li', null))),
          parentInjector: ulInjector);
      v.directive<NgSwitchDefault>(host.injector, NgSwitchDefault.new);
    }
  }, (v) {
    v.bind(0, s.value, (_) => switchRef.instance.ngSwitch = s.value);
    switchRef.ngDoCheckHooks();
    for (var i = 0; i < caseRefs.length; i++) {
      v.bind(i + 1, s.cases[i], (_) => caseRefs[i].instance.ngSwitchCase = s.cases[i]);
      caseRefs[i].ngDoCheckHooks();
    }
  });
  return (app.tick, () => html(doc));
}

class _CapturingErrorHandler extends ErrorHandler {
  final List<Object> errors = <Object>[];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

class _PluralState {
  num value = 0;
}

/// ```html
/// <ul [ngPlural]="value">
///   <ng-template ngPluralCase="=0"><li>you have no messages.</li></ng-template>
///   <ng-template ngPluralCase="one"><li>you have one message.</li></ng-template>
///   <ng-template ngPluralCase="other"><li>you have some messages.</li></ng-template>
/// </ul>
/// ```
Future<(void Function(), String Function())> _ngPlural(_PluralState s, Map<String, String> cases,
    {List<Object> providers = const []}) async {
  late DirectiveRef<NgPlural> pluralRef;
  final (app, doc, _) = await render((v) {
    final ul = v.element('ul', v.hostElement);
    final ulInjector = v.nodeInjector(ul);
    pluralRef = v.directive<NgPlural>(ulInjector, NgPlural.new);
    cases.forEach((pluralCase, text) {
      final host = v.template<Object?>(
          ul, (decl, ctx) => TplView<Object?>(decl, ctx, (t) => t.text(text, t.element('li', null))),
          parentInjector: ulInjector, attributes: {'ngPluralCase': pluralCase});
      v.directive<NgPluralCase>(host.injector, () => NgPluralCase(injectAttribute('ngPluralCase')));
    });
  }, (v) {
    v.bind(0, s.value, (_) => pluralRef.instance.ngPlural = s.value);
    pluralRef.ngDoCheckHooks();
  }, providers);
  return (app.tick, () => html(doc));
}

void main() {
  group('NgSwitch', () {
    group('switch value changes', () {
      test('should switch amongst when values', () async {
        final s = _SwitchState()..cases = <Object?>['a', 'b'];
        final (tick, out) = await _ngSwitch(s);
        expect(out(), '<ul></ul>');
        s.value = 'a';
        tick();
        expect(out(), '<ul><li>when0</li></ul>');
        s.value = 'b';
        tick();
        expect(out(), '<ul><li>when1</li></ul>');
        s.value = 'c';
        tick();
        expect(out(), '<ul></ul>');
      });

      test('should switch amongst when values with fallback to default', () async {
        final s = _SwitchState()..cases = <Object?>['a'];
        final (tick, out) = await _ngSwitch(s, defaults: 1);
        expect(out(), '<ul><li>default0</li></ul>');
        s.value = 'a';
        tick();
        expect(out(), '<ul><li>when0</li></ul>');
        s.value = 'b';
        tick();
        expect(out(), '<ul><li>default0</li></ul>');
        s.value = 'c';
        tick();
        expect(out(), '<ul><li>default0</li></ul>');
      });

      test('should support multiple whens with the same value', () async {
        final s = _SwitchState()..cases = <Object?>['a', 'b', 'a', 'b'];
        final (tick, out) = await _ngSwitch(s, defaults: 2);
        expect(out(), '<ul><li>default0</li><li>default1</li></ul>');
        s.value = 'a';
        tick();
        expect(out(), '<ul><li>when0</li><li>when2</li></ul>');
        s.value = 'b';
        tick();
        expect(out(), '<ul><li>when1</li><li>when3</li></ul>');
      });

      test('should use === to match cases', () async {
        final s = _SwitchState()
          ..cases = <Object?>[1]
          ..value = '1';
        final (tick, out) = await _ngSwitch(s, defaults: 1);
        expect(out(), '<ul><li>default0</li></ul>');
        s.value = 1.0; // same JS number
        tick();
        expect(out(), '<ul><li>when0</li></ul>');
      });

      test('should not match NaN (=== semantics)', () async {
        final s = _SwitchState()
          ..cases = <Object?>[double.nan]
          ..value = double.nan;
        final (_, out) = await _ngSwitch(s, defaults: 1);
        expect(out(), '<ul><li>default0</li></ul>');
      });
    });

    group('when values changes', () {
      test('should switch amongst when values', () async {
        final s = _SwitchState()
          ..cases = <Object?>['a', 'b']
          ..value = 'a';
        final (tick, out) = await _ngSwitch(s);
        expect(out(), '<ul><li>when0</li></ul>');
        s.cases = <Object?>['b', 'a'];
        tick();
        expect(out(), '<ul><li>when1</li></ul>');
        s.cases = <Object?>['c', 'c'];
        tick();
        expect(out(), '<ul></ul>');
      });
    });

    test('should render default without any cases', () async {
      final s = _SwitchState()..value = 'x';
      final (_, out) = await _ngSwitch(s, defaults: 1);
      expect(out(), '<ul><li>default0</li></ul>');
    });

    test('should throw an error when ngSwitchCase is used outside of ngSwitch', () async {
      await expectLater(
        render((v) {
          final host = v.template<Object?>(v.hostElement, (decl, ctx) => TplView<Object?>(decl, ctx, (_) {}));
          v.directive<NgSwitchCase>(host.injector, NgSwitchCase.new);
        }),
        throwsA(isA<RuntimeError>().having(
            (e) => e.toString(),
            'message',
            'NG02000: An element with the "ngSwitchCase" attribute (matching the "NgSwitchCase" directive) must be '
                'located inside an element with the "ngSwitch" attribute (matching "NgSwitch" directive)')),
      );
    }, skip: !ngDevModeEnabled ? 'dev mode only' : false);

    test('should throw an error when ngSwitchDefault is used outside of ngSwitch', () async {
      await expectLater(
        render((v) {
          final host = v.template<Object?>(v.hostElement, (decl, ctx) => TplView<Object?>(decl, ctx, (_) {}));
          v.directive<NgSwitchDefault>(host.injector, NgSwitchDefault.new);
        }),
        throwsA(isA<RuntimeError>().having((e) => e.toString(), 'message', contains('"ngSwitchDefault" attribute'))),
      );
    }, skip: !ngDevModeEnabled ? 'dev mode only' : false);
  });

  group('NgPlural', () {
    const cases = {'=0': 'you have no messages.', '=1': 'you have one message.', 'other': 'you have some messages.'};

    test('should display the template according to the exact value', () async {
      final s = _PluralState()..value = 0;
      final (tick, out) = await _ngPlural(s, cases);
      expect(out(), '<ul><li>you have no messages.</li></ul>');
      s.value = 1;
      tick();
      expect(out(), '<ul><li>you have one message.</li></ul>');
    });

    test('should display the template according to the category', () async {
      final s = _PluralState()..value = 2;
      final (tick, out) = await _ngPlural(s, {'=0': 'no', 'one': 'one', 'other': 'many'});
      expect(out(), '<ul><li>many</li></ul>');
      s.value = 1;
      tick();
      expect(out(), '<ul><li>one</li></ul>');
      s.value = 0;
      tick();
      expect(out(), '<ul><li>no</li></ul>');
    });

    test('should default to other when no matches are found', () async {
      final s = _PluralState()..value = 4;
      final (_, out) = await _ngPlural(s, {'=0': 'no', 'other': 'default'});
      expect(out(), '<ul><li>default</li></ul>');
    });

    test('should prioritize value matches over category matches', () async {
      final s = _PluralState()..value = 2;
      final (tick, out) = await _ngPlural(s, {'=2': 'you have two messages.', 'one': 'one', 'other': 'other'});
      expect(out(), '<ul><li>you have two messages.</li></ul>');
      s.value = 1;
      tick();
      expect(out(), '<ul><li>one</li></ul>');
    });

    test('should treat numeric case attributes as exact values', () async {
      final s = _PluralState()..value = 3;
      final (_, out) = await _ngPlural(s, {'3': 'three', 'other': 'other'});
      expect(out(), '<ul><li>three</li></ul>');
    });

    test('should use the LOCALE_ID of the injector', () async {
      registerLocaleData(localeFr);
      addTearDown(unregisterAllLocaleData);
      // `fr`: 0 and 1 are `one` (in `en`, 0 is `other`).
      final s = _PluralState()..value = 0;
      final (_, out) = await _ngPlural(s, {'one': 'one', 'other': 'other'},
          providers: [const ValueProvider(LOCALE_ID, 'fr')]);
      expect(out(), '<ul><li>one</li></ul>');
    });

    test('should throw when no case matches', () async {
      // Thrown from change detection: reported to the ErrorHandler.
      final handler = _CapturingErrorHandler();
      final s = _PluralState()..value = 5;
      await _ngPlural(s, {'=0': 'no'}, providers: [ValueProvider(ErrorHandler, handler)]);
      expect(handler.errors.map((e) => '$e'), contains('NG02308: No plural message found for value "5"'));
    });
  });
}
