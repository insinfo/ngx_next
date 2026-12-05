// Part of the sanitization layer (owned by lib/src/core/sanitization/): the
// browser platform's sanitization pieces, over package:web.
//
// Ports:
// * angular/packages/core/src/sanitization/inert_body.ts (`DOMParserHelper`,
//   `InertDocumentHelper`, `getInertBodyHelper`, `isDOMParserAvailable`);
// * angular/packages/core/src/util/dom.ts (`getFirstChild`, `getNextSibling`,
//   `getNodeName`, `clobberedElementError`) and `getTemplateContent` of
//   html_sanitizer.ts, i.e. the DOM-clobbering-aware accessors;
// * the `globalThis.trustedTypes` backend of
//   angular/packages/core/src/util/security/trusted_types{,_bypass}.ts,
//   feature-detected (a no-op without Trusted Types support).
//
// Every DOM property the sanitizer reads from the inert tree is read the way
// Angular reads it, so the clobbering protections behave identically under
// dart2js and dart2wasm: identity comparisons use JS `===` (`strictEquals`),
// and `nodeType`/`nodeName` are read as raw JS values and type-checked,
// because a `<form>` can shadow them with a named form control.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/application_ref.dart' show DOCUMENT;
import '../../core/di/injector.dart';
import '../../core/sanitization/dom_sanitizer.dart';
import '../../core/sanitization/inert_body.dart';
import '../../core/sanitization/sanitization.dart';
import '../../core/sanitization/sanitizer.dart';
import '../../core/sanitization/trusted_types.dart';

// ---------------------------------------------------------------------------
// Trusted Types backend
// ---------------------------------------------------------------------------

/// A Trusted Types policy created on `globalThis.trustedTypes`.
final class _JsTrustedTypePolicy implements TrustedTypePolicy {
  _JsTrustedTypePolicy(this._policy);

  final web.TrustedTypePolicy _policy;

  @override
  Object createHTML(String input) => _policy.createHTML(input, null);

  @override
  Object createScript(String input) => _policy.createScript(input, null);

  @override
  Object createScriptURL(String input) => _policy.createScriptURL(input, null);
}

JSString _identity(JSString s) => s;

/// Angular's lazy `getPolicy()` body: creates the named policy with identity
/// callbacks if `globalThis.trustedTypes` exists, swallowing the error
/// thrown when the name is already registered or disallowed by CSP (in such
/// cases strings are used, like in Angular).
TrustedTypePolicy? _createBrowserTrustedTypePolicy(String policyName) {
  final factory = globalContext.getProperty<JSAny?>('trustedTypes'.toJS);
  if (factory.isUndefinedOrNull || !factory.typeofEquals('object')) return null;
  try {
    final identity = _identity.toJS;
    final policy = (factory as web.TrustedTypePolicyFactory).createPolicy(
      policyName,
      web.TrustedTypePolicyOptions(createHTML: identity, createScript: identity, createScriptURL: identity),
    );
    return _JsTrustedTypePolicy(policy);
  } catch (_) {
    // trustedTypes.createPolicy throws if called with a name that is
    // already registered, even in report-only mode. Until the API changes,
    // catch the error not to break the applications functionally. In such
    // cases, the code will fall back to using strings.
    return null;
  }
}

/// Installs the `globalThis.trustedTypes` backend for the Trusted Types
/// helpers of trusted_types.dart. Feature-detected when a policy is first
/// needed; without Trusted Types support every helper returns plain strings.
void installBrowserTrustedTypes() => installTrustedTypePolicyFactory(_createBrowserTrustedTypePolicy);

@pragma('dart2js:prefer-inline')
JSAny _toJsTrusted(Object value) => value is String ? value.toJS : value as JSAny;

// ---------------------------------------------------------------------------
// Inert body strategies
// ---------------------------------------------------------------------------

/// Angular's `getInertBodyHelper(defaultDoc)`: the DOMParser strategy when
/// available, the inert `<template>` document strategy otherwise.
BrowserInertBodyHelper createBrowserInertBodyHelper(web.Document defaultDoc) {
  final inertDocumentHelper = InertDocumentHelper(defaultDoc);
  return isDOMParserAvailable() ? DOMParserHelper(inertDocumentHelper) : inertDocumentHelper;
}

/// We need to determine whether the DOMParser exists in the global context
/// and supports parsing HTML; HTML parsing support is not as wide as other
/// formats, see
/// https://developer.mozilla.org/en-US/docs/Web/API/DOMParser#Browser_compatibility.
bool isDOMParserAvailable() {
  try {
    final parser = web.DOMParser();
    final doc = parser.parseFromString(_toJsTrusted(trustedHTMLFromString('')), 'text/html');
    return (doc as JSAny?).isDefinedAndNotNull;
  } catch (_) {
    return false;
  }
}

/// [InertBodyHelper] over live (but inert) browser DOM nodes, with Angular's
/// DOM clobbering checks.
abstract class BrowserInertBodyHelper extends InertBodyHelper<web.Node> {
  const BrowserInertBodyHelper();

  @override
  String getInnerHtml(web.Node element) => ((element as web.Element).innerHTML as JSString).toDart;

  @override
  web.Node? getTemplateContent(web.Node node) {
    // `'content' in el && isTemplateElement(el) ? el.content : null`
    final js = node as JSObject;
    if (js.has('content') && _isTemplateElement(node)) {
      return (node as web.HTMLTemplateElement).content;
    }
    return null;
  }

  static bool _isTemplateElement(web.Node el) => _rawNodeType(el) == InertNodeType.element && _rawNodeName(el) == 'TEMPLATE';

  @override
  void removeAllChildren(web.Node parent) {
    var child = parent.firstChild;
    while (child != null) {
      (child as JSObject).callMethod<JSAny?>('remove'.toJS);
      child = parent.firstChild;
    }
  }

  @override
  web.Node? firstChild(web.Node node) => node.firstChild;

  @override
  web.Node? getFirstChild(web.Node node) {
    final firstChild = node.firstChild;
    // Make sure there is no `firstChild` clobbering: the real first child has
    // `node` as its parent and no previous sibling. Note that checking whether
    // the node is a descendant isn't enough, since a clobbering form control is
    // typically located inside the form itself.
    if (firstChild != null &&
        (!firstChild.parentNode.strictEquals(node).toDart || firstChild.previousSibling != null)) {
      throw _clobberedElementError(firstChild);
    }
    return firstChild;
  }

  @override
  web.Node? getNextSibling(web.Node node) {
    final nextSibling = node.nextSibling;
    // Make sure there is no `nextSibling` clobbering: navigating to
    // the next sibling and going back to the previous one should result
    // in the original node.
    if (nextSibling != null && !node.strictEquals(nextSibling.previousSibling).toDart) {
      throw _clobberedElementError(nextSibling);
    }
    return nextSibling;
  }

  @override
  int nodeType(web.Node node) => _rawNodeType(node);

  /// `node.nodeType`; a clobbered (non-number) value maps to -1.
  static int _rawNodeType(web.Node node) {
    final v = (node as JSObject).getProperty<JSAny?>('nodeType'.toJS);
    return v.typeofEquals('number') ? (v as JSNumber).toDartInt : -1;
  }

  /// `node.nodeName`, or null if clobbered.
  static String? _rawNodeName(web.Node node) {
    final v = (node as JSObject).getProperty<JSAny?>('nodeName'.toJS);
    return v.typeofEquals('string') ? (v as JSString).toDart : null;
  }

  /// Gets a reasonable nodeName, even for clobbered nodes.
  @override
  String getNodeName(web.Node node) =>
      // If the property is clobbered, assume it is an `HTMLFormElement`.
      _rawNodeName(node) ?? 'FORM';

  @override
  String nodeValue(web.Node node) => node.nodeValue ?? '';

  @override
  int attributeCount(web.Node element) => (element as web.Element).attributes.length;

  @override
  String attributeName(web.Node element, int index) => (element as web.Element).attributes.item(index)!.name;

  @override
  String attributeValue(web.Node element, int index) => (element as web.Element).attributes.item(index)!.value;

  @override
  String? getAttribute(web.Node element, String name) => (element as web.Element).getAttribute(name);

  static Error _clobberedElementError(web.Node node) {
    final outer = (node as JSObject).getProperty<JSAny?>('outerHTML'.toJS);
    return StateError('Action failed because the element is clobbered: '
        '${outer.typeofEquals('string') ? (outer as JSString).toDart : outer}');
  }
}

/// Uses DOMParser to create and fill an inert body element. This is the
/// default strategy used in browsers that support it.
class DOMParserHelper extends BrowserInertBodyHelper {
  DOMParserHelper(this._inertDocumentHelper);

  final InertBodyHelper<web.Node> _inertDocumentHelper;

  @override
  web.Node? getInertBodyElement(String html) {
    // We add these extra elements to ensure that the rest of the content is parsed as expected
    // e.g. leading whitespace is maintained and tags like `<meta>` do not get hoisted to the
    // `<head>` tag. Note that the `<body>` tag is closed implicitly to prevent unclosed tags
    // in `html` from consuming the otherwise explicit `</body>` tag.
    final prefixed = '<body><remove></remove>$html';
    try {
      final body = web.DOMParser().parseFromString(_toJsTrusted(trustedHTMLFromString(prefixed)), 'text/html').body;
      if (body == null) {
        // In some browsers (e.g. Mozilla/5.0 iPad AppleWebKit Mobile) the `body` property only
        // becomes available in the following tick of the JS engine. In that case we fall back to
        // the `inertDocumentHelper` instead.
        return _inertDocumentHelper.getInertBodyElement(prefixed);
      }
      final first = body.firstChild;
      if (first != null) (first as JSObject).callMethod<JSAny?>('remove'.toJS);
      return body;
    } catch (_) {
      return null;
    }
  }
}

/// Use an HTML5 `template` element to create and fill an inert DOM element.
/// This is the fallback strategy if the browser does not support DOMParser.
class InertDocumentHelper extends BrowserInertBodyHelper {
  InertDocumentHelper(web.Document defaultDoc)
      : _inertDocument = defaultDoc.implementation.createHTMLDocument('sanitization-inert');

  final web.Document _inertDocument;

  @override
  web.Node? getInertBodyElement(String html) {
    final templateEl = _inertDocument.createElement('template');
    templateEl.innerHTML = _toJsTrusted(trustedHTMLFromString(html));
    return templateEl;
  }
}

// ---------------------------------------------------------------------------
// Element introspection
// ---------------------------------------------------------------------------

/// [SanitizationDomAdapter] over live browser elements.
class BrowserSanitizationDomAdapter extends SanitizationDomAdapter {
  const BrowserSanitizationDomAdapter();

  @override
  String tagName(Object element) => (element as web.Element).tagName;

  @override
  String? namespaceUri(Object element) => (element as web.Element).namespaceURI;

  @override
  List<String> getAttributeNames(Object element) =>
      [for (final name in (element as web.Element).getAttributeNames().toDart) name.toDart];

  @override
  String? getAttribute(Object element, String name) => (element as web.Element).getAttribute(name);
}

// ---------------------------------------------------------------------------
// Providers
// ---------------------------------------------------------------------------

InertBodyHelper<web.Node> _createInertBodyHelper() => createBrowserInertBodyHelper(inject<Object>(DOCUMENT) as web.Document);

/// The browser platform's sanitization providers: installs the Trusted Types
/// backend, the DOMParser inert-body strategy (Angular's
/// `getInertBodyHelper(DOCUMENT)`), element introspection for host bindings,
/// `Sanitizer` (null by default, as in Angular) and `DomSanitizer`.
///
/// Add them to the browser application's platform providers, before the
/// user's providers (so that a user-provided `Sanitizer` wins).
List<Object> provideBrowserSanitization() => const [
      EnvironmentInitializer(installBrowserTrustedTypes),
      FactoryProvider(InertBodyHelper, _createInertBodyHelper),
      ValueProvider(SanitizationDomAdapter, BrowserSanitizationDomAdapter()),
      sanitizerInjectableDef,
      domSanitizerInjectableDef,
    ];
