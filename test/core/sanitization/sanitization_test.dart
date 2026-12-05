// Port of angular/packages/core/test/sanitization/sanitization_spec.ts, plus
// tests for the ngx_next-specific pieces: the SanitizationEnvironment (the
// LView[ENVIRONMENT] counterpart), custom Sanitizers, host bindings
// (`'#host'`), validateAttribute, validateAgainstEventProperties, Trusted
// Types promotion and the runtime/compiler security schema sync.
@TestOn('vm')
library;

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/compiler/schema/dom_security_schema.dart' as compiler;
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/sanitization/bypass.dart';
import 'package:ngx_next/src/core/sanitization/dom_sanitizer.dart';
import 'package:ngx_next/src/core/sanitization/dom_security_schema.dart';
import 'package:ngx_next/src/core/sanitization/inert_body.dart';
import 'package:ngx_next/src/core/sanitization/sanitization.dart';
import 'package:ngx_next/src/core/sanitization/sanitization_errors.dart';
import 'package:ngx_next/src/core/sanitization/sanitizer.dart';
import 'package:ngx_next/src/core/sanitization/trusted_types.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/inert_html.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

/// Angular's `Wrap` helper: an object whose `toString` is the value.
class Wrap {
  Wrap(this.value);
  final String value;
  @override
  String toString() => value;
}

/// The environment of a view with no custom Sanitizer (Angular's fake LView
/// with an empty ENVIRONMENT), on the server platform.
const SanitizationEnvironment env = SanitizationEnvironment(
  inertBodyHelper: Html5InertBodyHelper(),
  domAdapter: ServerSanitizationDomAdapter(),
);

Matcher throwsErrorMatching(Pattern pattern) =>
    throwsA(predicate((Object e) => pattern.allMatches(e.toString()).isNotEmpty, 'error matching $pattern'));

class _RecordingSanitizer extends Sanitizer {
  final List<(SecurityContext, Object?)> calls = [];
  String? result = 'SANITIZED';

  @override
  String? sanitize(SecurityContext context, Object? value) {
    calls.add((context, value));
    return result;
  }
}

/// A fake Trusted Types backend: wraps values so tests can see which policy
/// promoted them.
class _FakeTrusted {
  _FakeTrusted(this.policy, this.kind, this.value);
  final String policy;
  final String kind;
  final String value;
  @override
  String toString() => value;
}

class _FakePolicy implements TrustedTypePolicy {
  _FakePolicy(this.name);
  final String name;
  @override
  Object createHTML(String input) => _FakeTrusted(name, 'HTML', input);
  @override
  Object createScript(String input) => _FakeTrusted(name, 'Script', input);
  @override
  Object createScriptURL(String input) => _FakeTrusted(name, 'ScriptURL', input);
}

void main() {
  late void Function(String, String) originalSink;
  setUp(() {
    originalSink = consoleSink;
    consoleSink = (level, message) {};
  });
  tearDown(() => consoleSink = originalSink);

  group('sanitization', () {
    test('should sanitize html', () {
      expect(sanitizeHtml('<div></div>', env).toString(), '<div></div>');
      expect(sanitizeHtml(Wrap('<div></div>'), env).toString(), '<div></div>');
      expect(sanitizeHtml('<img src="javascript:true">', env).toString(), '<img src="unsafe:javascript:true">');
      expect(sanitizeHtml(Wrap('<img src="javascript:true">'), env).toString(), '<img src="unsafe:javascript:true">');
      expect(() => sanitizeHtml(bypassSanitizationTrustUrl('<img src="javascript:true">'), env),
          throwsErrorMatching(RegExp('Required a safe HTML, got a URL')));
      expect(sanitizeHtml(bypassSanitizationTrustHtml('<img src="javascript:true">'), env).toString(),
          '<img src="javascript:true">');
    });

    test('should not sanitize html sinks on concrete hosts with no HTML context', () {
      const html = '<script>evil</script><p>safe</p>';

      expect(sanitizeHtml(html, env, tagName: 'div', propName: 'srcdoc'), same(html));
      expect(sanitizeHtml(html, env, tagName: 'iframe', propName: 'srcdoc').toString(), '<p>safe</p>');
    });

    test('should sanitize url', () {
      expect(sanitizeUrl('http://server', env), 'http://server');
      expect(sanitizeUrl(Wrap('http://server'), env), 'http://server');
      expect(sanitizeUrl('javascript:true', env), 'unsafe:javascript:true');
      expect(sanitizeUrl(Wrap('javascript:true'), env), 'unsafe:javascript:true');
      expect(() => sanitizeUrl(bypassSanitizationTrustHtml('javascript:true'), env),
          throwsErrorMatching(RegExp('Required a safe URL, got a HTML')));
      expect(sanitizeUrl(bypassSanitizationTrustUrl('javascript:true'), env), 'javascript:true');
    });

    test('should sanitize resourceUrl', () {
      final error = RegExp('NG0904: unsafe value used in a resource URL context.*');
      expect(() => sanitizeResourceUrl('http://server', env), throwsErrorMatching(error));
      expect(() => sanitizeResourceUrl('javascript:true', env), throwsErrorMatching(error));
      expect(() => sanitizeResourceUrl(bypassSanitizationTrustHtml('javascript:true'), env),
          throwsErrorMatching(RegExp('Required a safe ResourceURL, got a HTML')));
      expect(sanitizeResourceUrl(bypassSanitizationTrustResourceUrl('javascript:true'), env).toString(),
          'javascript:true');
    });

    test('NG0904 links to its guide', () {
      expect(
          () => sanitizeResourceUrl('http://server', env),
          throwsA(predicate((Object e) =>
              e is RuntimeError &&
              e.code == -904 &&
              e.toString() ==
                  'NG0904: unsafe value used in a resource URL context (see $xssSecurityUrl). '
                      'Find more at https://angular.dev/errors/NG0904')));
    });

    test('should map null resourceUrls to an empty string', () {
      expect(sanitizeResourceUrl(null, env).toString(), '');
    });

    test('should sanitize style', () {
      expect(sanitizeStyle('red', env), 'red');
      expect(sanitizeStyle(Wrap('red'), env), 'red');
      expect(sanitizeStyle('url("http://server")', env), 'url("http://server")');
      expect(sanitizeStyle(Wrap('url("http://server")'), env), 'url("http://server")');
      expect(() => sanitizeStyle(bypassSanitizationTrustHtml('url("http://server")'), env),
          throwsErrorMatching(RegExp('Required a safe Style, got a HTML')));
      expect(sanitizeStyle(bypassSanitizationTrustStyle('url("http://server")'), env), 'url("http://server")');
    });

    test('should sanitize script', () {
      const error = 'NG0905: unsafe value used in a script context';
      expect(() => sanitizeScript('true', env), throwsErrorMatching(error));
      expect(() => sanitizeScript('true', env), throwsErrorMatching(error));
      expect(() => sanitizeScript(bypassSanitizationTrustHtml('true'), env),
          throwsErrorMatching(RegExp('Required a safe Script, got a HTML')));
      expect(sanitizeScript(bypassSanitizationTrustScript('true'), env).toString(), 'true');
    });

    test('should select correct sanitizer for URL props', () {
      // making sure security schema we have on compiler side is in sync with the `getUrlSanitizer`
      // runtime function definition
      final schema = securitySchemaForTesting();
      final sanitizerByContext = <SecurityContext, UrlSanitizerFn>{
        SecurityContext.URL: sanitizeUrl,
        SecurityContext.RESOURCE_URL: sanitizeResourceUrl,
      };

      var checked = 0;
      schema.forEach((prop, nsSchema) {
        nsSchema.forEach((ns, tagSchema) {
          // Namespaced entries are resolved through the element's namespace; covered below.
          if (ns != '') return;
          tagSchema.forEach((tag, context) {
            if (context != SecurityContext.URL && context != SecurityContext.RESOURCE_URL) return;
            checked++;
            expect(getUrlSanitizer(env, tag, prop), same(sanitizerByContext[context]),
                reason: 'ns: $ns, tag: $tag, prop: $prop, context: $context');
          });
        });
      });
      expect(checked, greaterThan(0));
    });

    test('should select the URL sanitizer of namespaced elements', () {
      expect(getUrlSanitizer(env, 'a', 'href', namespace: 'svg'), same(sanitizeUrl));
      expect(getUrlSanitizer(env, 'mi', 'href', namespace: 'math'), same(sanitizeUrl));
      expect(getUrlSanitizer(env, ':math:mi', 'href'), same(sanitizeUrl));
      expect(getUrlSanitizer(env, ':svg:a', 'xlink:href'), same(sanitizeUrl));
      expect(getUrlSanitizer(env, 'circle', 'href', namespace: 'svg'), isNull);
    });

    test('should select URL sanitizer case-insensitively', () {
      expect(getUrlSanitizer(env, 'IFRAME', 'SRC'), same(sanitizeResourceUrl));
      expect(getUrlSanitizer(env, 'IFRAME', 'src'), same(sanitizeResourceUrl));
      expect(getUrlSanitizer(env, 'iframe', 'SRC'), same(sanitizeResourceUrl));

      expect(getUrlSanitizer(env, 'DiV', 'DaTa'), isNull);
      expect(getUrlSanitizer(env, 'A', 'HREF'), same(sanitizeUrl));
    });

    test('should sanitize URL or ResourceURL case-insensitively', () {
      final error = RegExp('NG0904: unsafe value used in a resource URL context.*');

      expect(() => sanitizeUrlOrResourceUrl('http://server', env, 'IFRAME', 'SRC'), throwsErrorMatching(error));
      expect(() => sanitizeUrlOrResourceUrl('http://server', env, 'IFRAME', 'src'), throwsErrorMatching(error));
      expect(() => sanitizeUrlOrResourceUrl('http://server', env, 'iframe', 'SRC'), throwsErrorMatching(error));
      expect(sanitizeUrlOrResourceUrl('javascript:true', env, 'A', 'HREF'), 'unsafe:javascript:true');
    });

    test('should sanitize resourceUrls via sanitizeUrlOrResourceUrl', () {
      final error = RegExp('NG0904: unsafe value used in a resource URL context.*');
      expect(() => sanitizeUrlOrResourceUrl('http://server', env, 'iframe', 'src'), throwsErrorMatching(error));
      expect(() => sanitizeUrlOrResourceUrl('javascript:true', env, 'iframe', 'src'), throwsErrorMatching(error));
      expect(() => sanitizeUrlOrResourceUrl(bypassSanitizationTrustHtml('javascript:true'), env, 'iframe', 'src'),
          throwsErrorMatching(RegExp('Required a safe ResourceURL, got a HTML')));
      expect(
          sanitizeUrlOrResourceUrl(bypassSanitizationTrustResourceUrl('javascript:true'), env, 'iframe', 'src')
              .toString(),
          'javascript:true');
    });

    test('should sanitize urls via sanitizeUrlOrResourceUrl', () {
      expect(sanitizeUrlOrResourceUrl('http://server', env, 'a', 'href'), 'http://server');
      expect(sanitizeUrlOrResourceUrl(Wrap('http://server'), env, 'a', 'href'), 'http://server');
      expect(sanitizeUrlOrResourceUrl('javascript:true', env, 'a', 'href'), 'unsafe:javascript:true');
      expect(sanitizeUrlOrResourceUrl(Wrap('javascript:true'), env, 'a', 'href'), 'unsafe:javascript:true');
      expect(() => sanitizeUrlOrResourceUrl(bypassSanitizationTrustHtml('javascript:true'), env, 'a', 'href'),
          throwsErrorMatching(RegExp('Required a safe URL, got a HTML')));
      expect(sanitizeUrlOrResourceUrl(bypassSanitizationTrustUrl('javascript:true'), env, 'a', 'href'),
          'javascript:true');

      expect(sanitizeUrlOrResourceUrl('javascript:true', env, 'div', 'data'), 'javascript:true');
    });

    test('should trust constant strings', () {
      // Angular also checks at runtime that its template literal has no interpolation; the ngx
      // compiler only ever passes string literals, so there is nothing to check here.
      expect(trustConstantHtml('<h1>good</h1>').toString(), '<h1>good</h1>');
      expect(trustConstantResourceUrl('http://good.com').toString(), 'http://good.com');
    });

    test('resource URLs are allowed in URL contexts (strictly more trusted)', () {
      expect(sanitizeUrl(bypassSanitizationTrustResourceUrl('javascript:x'), env), 'javascript:x');
    });
  });

  group('host bindings (#host)', () {
    test('resolve the security context from the native element', () {
      final iframe = SElement('iframe');
      final a = SElement('a');
      final svgA = SElement('a', 'svg');
      final svgCircle = SElement('circle', 'svg');

      expect(() => sanitizeUrlOrResourceUrl('http://x', env, '#host', 'src', element: iframe),
          throwsErrorMatching('NG0904'));
      expect(sanitizeUrlOrResourceUrl('javascript:x', env, '#host', 'href', element: a), 'unsafe:javascript:x');
      expect(sanitizeUrlOrResourceUrl('javascript:x', env, '#host', 'href', element: svgA), 'unsafe:javascript:x');
      expect(sanitizeUrlOrResourceUrl('javascript:x', env, '#host', 'href', element: svgCircle), 'javascript:x');
      expect(sanitizeHtml('<script>x</script>y', env, tagName: '#host', propName: 'srcdoc', element: iframe), 'y');
      expect(sanitizeHtml('<script>x</script>y', env, tagName: '#host', propName: 'srcdoc', element: a),
          '<script>x</script>y');
    });

    test('without an element, the tag is used as is (Angular with no selected TNode)', () {
      expect(sanitizeHtml('<script>x</script>y', env, tagName: '#host', propName: 'innerHTML'), 'y');
      expect(sanitizeUrlOrResourceUrl('javascript:x', env, '#host', 'href'), 'javascript:x');
    });

    test('fail closed when the platform provides no element introspection', () {
      const noDom = SanitizationEnvironment(inertBodyHelper: Html5InertBodyHelper());
      expect(() => sanitizeUrlOrResourceUrl('x', noDom, '#host', 'src', element: SElement('iframe')),
          throwsA(isA<StateError>()));
    });
  });

  group('SanitizationEnvironment', () {
    test('a custom Sanitizer takes over every context', () {
      final sanitizer = _RecordingSanitizer();
      final custom = SanitizationEnvironment(sanitizer: sanitizer);
      expect(sanitizeHtml('<b>', custom), 'SANITIZED');
      expect(sanitizeStyle('s', custom), 'SANITIZED');
      expect(sanitizeUrl('u', custom), 'SANITIZED');
      expect(sanitizeResourceUrl('r', custom), 'SANITIZED');
      expect(sanitizeScript('j', custom), 'SANITIZED');
      expect(sanitizer.calls.map((c) => c.$1), [
        SecurityContext.HTML,
        SecurityContext.STYLE,
        SecurityContext.URL,
        SecurityContext.RESOURCE_URL,
        SecurityContext.SCRIPT,
      ]);
      // Null results map to ''.
      sanitizer.result = null;
      expect(sanitizeHtml('<b>', custom), '');
      expect(sanitizeResourceUrl(null, custom), '');
    });

    test('fromInjector resolves the platform providers', () {
      final injector = Injector.create(providers: provideServerSanitization());
      final resolved = SanitizationEnvironment.fromInjector(injector);
      expect(resolved.sanitizer, isNull);
      expect(resolved.inertBodyHelper, isA<Html5InertBodyHelper>());
      expect(resolved.domAdapter, isA<ServerSanitizationDomAdapter>());
      expect(sanitizeHtml('<b onclick="x">y</b>', resolved), '<b>y</b>');
      // Angular's `Sanitizer` root factory returns null; DomSanitizer is available.
      expect(injector.get<Sanitizer?>(Sanitizer), isNull);
      expect(injector.get<DomSanitizer>(DomSanitizer), isA<DomSanitizerImpl>());
    });

    test('a user provided Sanitizer wins over the platform default', () {
      final custom = _RecordingSanitizer();
      final injector = Injector.create(providers: [...provideServerSanitization(), ValueProvider(Sanitizer, custom)]);
      expect(SanitizationEnvironment.fromInjector(injector).sanitizer, same(custom));
    });

    test('HTML sanitization fails closed without an inert body strategy', () {
      expect(() => sanitizeHtml('<b>', const SanitizationEnvironment()), throwsA(isA<StateError>()));
      // Bypassed values do not need it.
      expect(sanitizeHtml(bypassSanitizationTrustHtml('<b>'), const SanitizationEnvironment()), '<b>');
    });
  });

  group('validateAttribute', () {
    late SDocument doc;
    late ServerRenderer renderer;
    setUp(() {
      doc = SDocument();
      renderer = ServerRenderer(doc);
    });

    test('lets non-sensitive attributes through', () {
      expect(validateAttribute('x', env, 'div', 'title'), 'x');
      expect(validateAttribute('x', env, 'iframe', 'title', element: SElement('iframe'), renderer: renderer), 'x');
    });

    test('neutralizes and rejects security-sensitive iframe bindings', () {
      final iframe = SElement('iframe')..setAttribute('src', 'https://x');
      doc.body.appendChild(iframe);
      expect(
          () => validateAttribute('allow-scripts', env, 'iframe', 'sandbox',
              element: iframe, renderer: renderer, component: 'AppComponent'),
          throwsA(predicate((Object e) =>
              e is RuntimeError &&
              e.code == -910 &&
              e.toString().startsWith('NG0910: Angular has detected that the `sandbox` was applied as a binding '
                  "to the <iframe> element (used in the 'AppComponent' component template). For security "
                  'reasons, the `sandbox` can be set on the <iframe> element as a static attribute only. \n'
                  'To fix this, switch the `sandbox` binding to a static attribute in a template or in host '
                  'bindings section.'))));
      expect(iframe.parent, isNull);
      expect(iframe.getAttribute('src'), '');
    });

    test('checks SVG animation targets', () {
      final animate = SElement('animate', 'svg')..setAttribute('attributeName', 'HREF');
      expect(() => validateAttribute('javascript:x', env, 'animate', 'to', element: animate, namespace: 'svg', renderer: renderer),
          throwsErrorMatching("NG0910: Angular has detected that the `to` was applied as a binding to the <animate> "
              "element. For security reasons, the `to` can be set on the <animate> element as a static attribute "
              "only when the \"attributeName\" is set to 'HREF'."));
      final safe = SElement('animate', 'svg')..setAttribute('attributeName', 'fill');
      expect(validateAttribute('red', env, 'animate', 'to', element: safe, namespace: 'svg', renderer: renderer), 'red');
      // `attributeName` itself can never be bound.
      expect(() => validateAttribute('href', env, 'animate', 'attributeName', element: safe, namespace: 'svg'),
          throwsErrorMatching('NG0910'));
    });

    test('resolves #host elements', () {
      final set = SElement('set', 'svg')..setAttribute('attributename', 'xlink:href');
      expect(() => validateAttribute('x', env, '#host', 'to', element: set, renderer: renderer),
          throwsErrorMatching("is set to 'xlink:href'"));
      expect(validateAttribute('x', env, '#host', 'sandbox', element: SElement('div'), renderer: renderer), 'x');
    });
  });

  group('validateAgainstEventProperties', () {
    test('rejects on* properties', () {
      expect(
          () => validateAgainstEventProperties('onclick'),
          throwsErrorMatching("NG0306: Binding to event property 'onclick' is disallowed for security reasons, "
              "please use (click)=...\nIf 'onclick' is a directive input, make sure the directive is imported "
              'by the current module.'));
      expect(() => validateAgainstEventProperties('xlink:onLoad'), throwsErrorMatching('please use (Load)=...'));
      expect(() => validateAgainstEventProperties(':foo'),
          throwsErrorMatching("NG0306: Invalid property name ':foo'. Property names cannot start with a colon."));
      validateAgainstEventProperties('title');
      validateAgainstEventProperties('xlink:href');
    });
  });

  group('Trusted Types', () {
    tearDown(debugResetTrustedTypes);

    test('without a backend, plain strings are used', () {
      expect(trustedHTMLFromString('a'), 'a');
      expect(trustedScriptURLFromString('a'), 'a');
      expect(trustedHTMLFromStringBypass('a'), 'a');
      expect(trustedScriptFromStringBypass('a'), 'a');
      expect(trustedScriptURLFromStringBypass('a'), 'a');
    });

    test('policies are created lazily, once, with Angular\'s names', () {
      final created = <String>[];
      installTrustedTypePolicyFactory((name) {
        created.add(name);
        return _FakePolicy(name);
      });
      expect(created, isEmpty);
      final html = sanitizeHtml('<b>x</b>', env) as _FakeTrusted;
      expect((html.policy, html.kind, html.value), ('angular', 'HTML', '<b>x</b>'));
      final bypass = sanitizeHtml(bypassSanitizationTrustHtml('<script>'), env) as _FakeTrusted;
      expect((bypass.policy, bypass.kind), ('angular#unsafe-bypass', 'HTML'));
      final url = sanitizeResourceUrl(bypassSanitizationTrustResourceUrl('u'), env) as _FakeTrusted;
      expect((url.policy, url.kind), ('angular#unsafe-bypass', 'ScriptURL'));
      final script = sanitizeScript(bypassSanitizationTrustScript('s'), env) as _FakeTrusted;
      expect((script.policy, script.kind), ('angular#unsafe-bypass', 'Script'));
      final constant = trustConstantResourceUrl('c') as _FakeTrusted;
      expect((constant.policy, constant.kind), ('angular', 'ScriptURL'));
      sanitizeHtml('<i>', env);
      expect(created, ['angular', 'angular#unsafe-bypass']);
      // URL and style contexts are never promoted.
      expect(sanitizeUrl('http://x', env), 'http://x');
      expect(sanitizeStyle('red', env), 'red');
    });

    test('a policy that cannot be created falls back to strings', () {
      installTrustedTypePolicyFactory((name) => null);
      expect(sanitizeHtml('<b>x</b>', env), '<b>x</b>');
      expect(trustedScriptURLFromStringBypass('u'), 'u');
    });

    test('only the first backend is used', () {
      installTrustedTypePolicyFactory(_FakePolicy.new);
      installTrustedTypePolicyFactory((name) => null);
      expect(trustedHTMLFromString('x'), isA<_FakeTrusted>());
    });
  });

  group('security schema', () {
    test('runtime copy is in sync with the compiler copy', () {
      final runtime = securitySchemaForTesting();
      final compilerSchema = compiler.SECURITY_SCHEMA();
      expect(runtime.keys.toSet(), compilerSchema.keys.toSet());
      for (final prop in compilerSchema.keys) {
        final c = compilerSchema[prop]!;
        final r = runtime[prop]!;
        expect(r.keys.toSet(), c.keys.toSet(), reason: prop);
        for (final ns in c.keys) {
          expect({for (final e in r[ns]!.entries) e.key: e.value.name},
              {for (final e in c[ns]!.entries) e.key: e.value.name},
              reason: '$prop/$ns');
        }
      }
      // And the enums agree on order (Angular's numeric values).
      expect(SecurityContext.values.map((v) => v.name), compiler.SecurityContext.values.map((v) => v.name));
    });

    test('checkSecurityContext', () {
      expect(checkSecurityContext('div', 'innerHTML'), SecurityContext.HTML);
      expect(checkSecurityContext('DIV', 'INNERHTML'), SecurityContext.HTML);
      expect(checkSecurityContext('iframe', 'srcdoc'), SecurityContext.HTML);
      expect(checkSecurityContext('div', 'srcdoc'), SecurityContext.NONE);
      expect(checkSecurityContext('a', '::href'), SecurityContext.URL);
      expect(checkSecurityContext('div', 'style'), SecurityContext.STYLE);
      expect(checkSecurityContext('object', 'data'), SecurityContext.RESOURCE_URL);
      expect(checkSecurityContext('mi', 'href', 'math'), SecurityContext.URL);
      expect(checkSecurityContext('a', 'href', 'svg'), SecurityContext.URL);
      // SVG animation elements outside an <svg> still get the SVG context.
      expect(checkSecurityContext('animate', 'to'), SecurityContext.ATTRIBUTE_NO_BINDING);
      expect(checkSecurityContext('animateMotion', 'attributeName'), SecurityContext.ATTRIBUTE_NO_BINDING);
      expect(checkSecurityContext('unknown', 'sandbox'), SecurityContext.ATTRIBUTE_NO_BINDING);
      expect(checkSecurityContext('div', 'title'), SecurityContext.NONE);
    });
  });

  test('InertBodyHelper is the DI token of the platform strategy', () {
    final injector = Injector.create(providers: provideServerSanitization());
    expect(injector.get<InertBodyHelper<Object>>(InertBodyHelper), isA<Html5InertBodyHelper>());
  });
}
