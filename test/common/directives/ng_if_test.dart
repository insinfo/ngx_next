import 'package:ngx_next/src/common/directives/ng_if.dart';
import 'package:ngx_next/src/core/view/control_flow.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:test/test.dart';

import 'harness.dart';

/// `<div><ng-template [ngIf]="cond" [ngIfElse]="elseRef"><span>{{ctx}}</span></ng-template></div>`
/// plus `<ng-template #elseBlock><b>else</b></ng-template>` /
/// `<ng-template #thenBlock><i>then</i></ng-template>`.
class _State {
  Object? cond = true;
  bool useElse = false;
  bool useThen = false;
  bool bindElse = false;
  bool bindThen = false;
  late TemplateRef<Object?> elseRef;
  late TemplateRef<Object?> thenRef;
  late NgIf<Object?> dir;
}

Future<(void Function(), String Function(), _State)> _setup([_State? state]) async {
  final s = state ?? _State();
  late DirectiveRef<NgIf<Object?>> dirRef;
  final (app, doc, _) = await render((v) {
    final div = v.element('div', v.hostElement);
    final host = v.template<NgIfContext<Object?>>(
      div,
      (decl, ctx) => TplView<NgIfContext<Object?>>(decl, ctx, (t) {
        final span = t.element('span', null);
        t.nodes['t'] = t.text('', span);
      }, (t) {
        t.bindText(0, t.nodes['t']!, 'v=${t.context.ngIf}|i=${t.context.$implicit}');
      }),
    );
    final elseHost = v.template<Object?>(
        v.hostElement, (decl, ctx) => TplView<Object?>(decl, ctx, (t) => t.text('else', t.element('b', null))));
    final thenHost = v.template<Object?>(
        v.hostElement, (decl, ctx) => TplView<Object?>(decl, ctx, (t) => t.text('then', t.element('i', null))));
    s.elseRef = elseHost.templateRef;
    s.thenRef = thenHost.templateRef;
    dirRef = v.directive<NgIf<Object?>>(host.injector, NgIf<Object?>.new);
    s.dir = dirRef.instance;
  }, (v) {
    final d = dirRef.instance;
    v.bind(0, s.cond, (_) => d.ngIf = s.cond);
    // Like a template, only inputs that are bound are set.
    if (s.bindElse) v.bind(1, s.useElse ? s.elseRef : null, (_) => d.ngIfElse = s.useElse ? s.elseRef : null);
    if (s.bindThen) v.bind(2, s.useThen ? s.thenRef : null, (_) => d.ngIfThen = s.useThen ? s.thenRef : null);
    dirRef.ngDoCheckHooks();
  });
  return (app.tick, () => html(doc), s);
}

void main() {
  group('ngIf directive', () {
    test('should work in a template element', () async {
      final (tick, out, s) = await _setup();
      expect(out(), '<div><span>v=true|i=true</span></div>');
      s.cond = false;
      tick();
      expect(out(), '<div></div>');
    });

    test('should toggle node when condition changes', () async {
      final (tick, out, s) = await _setup(_State()..cond = false);
      expect(out(), '<div></div>');
      s.cond = true;
      tick();
      expect(out(), '<div><span>v=true|i=true</span></div>');
      s.cond = false;
      tick();
      expect(out(), '<div></div>');
    });

    test('should use JS truthiness for the condition', () async {
      final (tick, out, s) = await _setup(_State()..cond = 0);
      expect(out(), '<div></div>');
      for (final falsy in <Object?>['', null, double.nan, false, 0.0]) {
        s.cond = falsy;
        tick();
        expect(out(), '<div></div>', reason: '$falsy');
      }
      for (final truthy in <Object?>['a', 1, -1, <Object?>[], <Object?, Object?>{}]) {
        s.cond = 'reset-$truthy';
        tick();
        s.cond = truthy;
        tick();
        expect(out(), startsWith('<div><span>'), reason: '$truthy');
      }
    });

    test('should not recreate the view while the condition stays truthy', () async {
      final (tick, out, s) = await _setup(_State()..cond = 'a');
      expect(out(), '<div><span>v=a|i=a</span></div>');
      s.cond = 'b';
      tick();
      // Same view, context updated in place.
      expect(out(), '<div><span>v=b|i=b</span></div>');
    });

    group('then/else templates', () {
      test('should support else', () async {
        final (tick, out, s) = await _setup(_State()
          ..cond = false
          ..useElse = true
          ..bindElse = true);
        expect(out(), '<div><b>else</b></div>');
        s.cond = true;
        tick();
        expect(out(), '<div><span>v=true|i=true</span></div>');
        s.cond = false;
        tick();
        expect(out(), '<div><b>else</b></div>');
      });

      test('should support then and else', () async {
        final (tick, out, s) = await _setup(_State()
          ..cond = false
          ..useElse = true
          ..bindElse = true
          ..useThen = true
          ..bindThen = true);
        expect(out(), '<div><b>else</b></div>');
        s.cond = true;
        tick();
        expect(out(), '<div><i>then</i></div>');
        s.cond = false;
        tick();
        expect(out(), '<div><b>else</b></div>');
      });

      test('should support removing the then/else templates', () async {
        final (tick, out, s) = await _setup(_State()
          ..cond = true
          ..useElse = true
          ..bindElse = true
          ..useThen = true
          ..bindThen = true);
        expect(out(), '<div><i>then</i></div>');
        s.useThen = false;
        tick();
        // then template cleared: nothing rendered for a truthy condition.
        expect(out(), '<div></div>');
        s.cond = false;
        tick();
        expect(out(), '<div><b>else</b></div>');
        s.useElse = false;
        tick();
        expect(out(), '<div></div>');
      });
    });

    test('should expose the condition through NgIfContext', () async {
      final ctx = NgIfContext<String>();
      expect(ctx.$implicit, isNull);
      expect(ctx.ngIf, isNull);
    });
  });
}
