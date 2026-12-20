// The debug tools of the browser: `enableDebugTools` (platform-browser/test/
// browser/tools/tools_spec.ts), `ng.enableProfiling` and the formatter of
// signals (core/test/signals/formatter_spec.ts).
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/browser.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/browser/debug_global_utils.dart' show publishBrowserGlobalUtils, toJsDebugValue;
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'debug_tools_browser_test.ngx.dart';

import 'package:ngx_next/src/common/util/js_values.dart';

@Component(selector: 'debug-app', template: '{{ check() }}')
class DebugApp {
  int checks = 0;

  String check() {
    checks++;
    return '';
  }
}

JSObject get _ng => globalContext['ng'] as JSObject;

/// The text of a JsonML tree, and `[value]` for the references to objects.
String render(JSAny? node) {
  final value = dartOf(node);
  String visit(Object? n) {
    if (n is! List) return '$n';
    if (n.first == 'object') return '[${(n[1] as Map)['object']}]';
    return [
      for (final child in n.skip(1))
        if (child is! Map) visit(child),
    ].join();
  }

  return visit(value);
}

void main() {
  test('enableDebugTools publishes the profiler', () async {
    web.document.body!.append(web.document.createElement('debug-app'));
    final app = await createApplication();
    final ref = app.bootstrap(DebugAppNgDef);
    expect(enableDebugTools(ref), same(ref));
    final before = ref.instance.checks;
    final profiler = _ng['profiler'] as JSObject;
    final result = profiler.callMethod<JSObject>('timeChangeDetection'.toJS);
    final ticks = (result['numTicks'] as JSNumber).toDartInt;
    expect(ticks, greaterThanOrEqualTo(5));
    expect((result['msPerTick'] as JSNumber).toDartDouble, greaterThan(0));
    expect(ref.instance.checks, greaterThanOrEqualTo(before));

    disableDebugTools();
    expect(_ng['profiler'], isNull);
    app.destroy();
  });

  test('enableProfiling is published', () {
    publishBrowserGlobalUtils();
    final stop = _ng.callMethod<JSFunction>('enableProfiling'.toJS);
    stop.callAsFunction();
  });

  group('the formatter of signals', () {
    late JSObject formatter;
    setUpAll(() {
      publishBrowserGlobalUtils();
      formatter = (globalContext['devtoolsFormatters'] as JSArray<JSObject>).toDart.last;
    });

    String? header(Object? value, [JSObject? config]) {
      // As `console.log` receives it.
      final node = formatter.callMethod<JSAny?>('header'.toJS, toJsDebugValue(value), config);
      return node == null ? null : render(node);
    }

    bool hasBody(Object? value, [JSObject? config]) =>
        formatter.callMethod<JSBoolean>('hasBody'.toJS, toJsDebugValue(value), config).toDart;

    final skip = JSObject()..['ngSkipFormatting'] = true.toJS;

    test('headers', () {
      expect(header(signal(123)), 'Signal([123])');
      expect(header(signal('text')), 'Signal([text])');
      expect(header(signal<int?>(null)), 'Signal(null)');
      expect(header(computed(() => true)), 'Computed([true])');
      expect(header(linkedSignal(() => 1).asReadonly()), 'Computed([1])');
      expect(header(signal([1, 2, 3])), 'Signal(Array(3))');
      expect(header(signal({'a': 1})), 'Signal({…})');
      expect(header(signal(() {})), 'Signal(() => {…})');
      expect(header(signal<Object>(web.document.createElement('div'))), 'Signal(<div>)');
      expect(header(signal(signal(1))), 'Signal(Signal([1]))');
      expect(header(computed<int>(() => throw StateError('no'))), 'Signal(⚠️ Error): Bad state: no');
      expect(header(signal(1), skip), isNull);
    });

    test('other values are not formatted', () {
      for (final value in [1, 'a', [1], {'a': 1}, null]) {
        expect(header(value), isNull, reason: '$value');
        expect(hasBody(value), isFalse, reason: '$value');
      }
    });

    test('bodies', () {
      expect(hasBody(signal(1)), isTrue);
      expect(hasBody(signal(1), skip), isFalse);
      expect(hasBody(computed<int>(() => throw StateError('no'))), isFalse);
      final body = formatter.callMethod<JSAny?>('body'.toJS, toJsDebugValue(signal(7)));
      expect(render(body), startsWith('Signal value: [7]Signal object: ['));
    });

    test('is installed once', () {
      final installed = (globalContext['devtoolsFormatters'] as JSArray).toDart.length;
      publishBrowserGlobalUtils();
      expect((globalContext['devtoolsFormatters'] as JSArray).toDart.length, installed);
    });

    test('a signal logged by the application', () {
      // Dart objects are JS objects when compiled to JavaScript.
      final Object raw = signal(5);
      // ignore: invalid_runtime_check_with_js_interop_types
      JSAny? header(Object value) => formatter.callMethod<JSAny?>('header'.toJS, value as JSAny);
      expect(render(header(raw)), 'Signal([5])');
      // Another Dart object.
      expect(header(DebugApp()), isNull);
    }, skip: const bool.fromEnvironment('dart.tool.dart2wasm') ? 'Dart objects are not JS objects' : null);
  });
}
