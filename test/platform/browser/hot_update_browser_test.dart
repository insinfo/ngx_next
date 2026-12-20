// The hook of the page that `ngx serve` replaces component definitions with
// (hot module replacement), called as the dev client does.
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:ngx_next/browser.dart';
import 'package:ngx_next/core.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'hot_update_browser_test.ngx.dart';

@JS('ngxReplaceMetadata')
external void _replace(ExternalDartReference<Object> current, ExternalDartReference<Object> replacement);

@JS('ngxApplyReplacements')
external bool _apply();

/// Declares the new template: a test cannot compile a class twice.
@Component(selector: 'hot-app-next', template: '<b>{{ count() }}</b>')
class NextHotApp {
  final count = signal(0);
}

@Component(selector: 'hot-app', template: '<i>{{ count() }}</i>')
class HotApp extends NextHotApp {}

@Directive(selector: '[hot]')
class HotDirective {}

void main() {
  test('the page replaces the template of a running component', () async {
    web.document.body!.append(web.document.createElement('hot-app'));
    final app = await createApplication();
    addTearDown(app.destroy);
    final ref = app.bootstrap(HotAppNgDef);
    final element = web.document.querySelector('hot-app')!;
    ref.instance.count.set(3);
    app.tick();
    expect(element.textContent, '3');
    expect(element.querySelector('i'), isNotNull);

    bool replace(Object current, Object replacement) {
      _replace(current.toExternalReference, replacement.toExternalReference);
      return _apply();
    }

    expect(replace(HotAppNgDef, NextHotAppNgDef), isTrue);
    expect(element.querySelector('i'), isNull);
    expect(element.querySelector('b')!.textContent, '3', reason: 'the instance and its state are kept');

    expect(replace(HotDirectiveNgDef, HotDirectiveNgDef), isTrue, reason: 'it has no view');
  });
}
