// Part of the sanitization layer (owned by lib/src/core/sanitization/): the
// server platform's sanitization providers.
//
// Angular's platform-server sanitizes with Domino's inert `<template>`
// document. ngx_next uses the pure-Dart WHATWG HTML parser instead
// (lib/src/core/sanitization/html5/, which reuses the ml_parser's named
// character reference table) through `Html5InertBodyHelper`, which mirrors
// the browser's DOMParser strategy so that server and browser sanitize to the
// same output.
import '../../core/di/injector.dart';
import '../../core/render/renderer.dart' show namespaceUris;
import '../../core/sanitization/dom_sanitizer.dart';
import '../../core/sanitization/html5/dom.dart' show HtmlNamespace, asciiUpperCase;
import '../../core/sanitization/html5_inert_body.dart';
import '../../core/sanitization/inert_body.dart';
import '../../core/sanitization/sanitization.dart';
import '../../core/sanitization/sanitizer.dart';
import 'dom.dart';

export '../../core/sanitization/html5_inert_body.dart' show Html5InertBodyHelper;

/// [SanitizationDomAdapter] over the server DOM (platform/server/dom.dart).
class ServerSanitizationDomAdapter extends SanitizationDomAdapter {
  const ServerSanitizationDomAdapter();

  @override
  String tagName(Object element) {
    final e = element as SElement;
    // DOM `tagName` is upper-cased for HTML elements only.
    return e.namespace == null ? asciiUpperCase(e.tagName) : e.tagName;
  }

  @override
  String? namespaceUri(Object element) {
    final ns = (element as SElement).namespace;
    return ns == null ? HtmlNamespace.html : (namespaceUris[ns] ?? ns);
  }

  @override
  List<String> getAttributeNames(Object element) => (element as SElement).attributes.keys.toList();

  @override
  String? getAttribute(Object element, String name) => (element as SElement).getAttribute(name);
}

/// The server platform's sanitization providers: the pure-Dart inert-body
/// strategy, element introspection for host bindings, `Sanitizer` (null by
/// default, as in Angular) and `DomSanitizer`.
///
/// Add them to the server application's platform providers, before the
/// user's providers (so that a user-provided `Sanitizer` wins).
List<Object> provideServerSanitization() => const [
      ValueProvider(InertBodyHelper, Html5InertBodyHelper()),
      ValueProvider(SanitizationDomAdapter, ServerSanitizationDomAdapter()),
      sanitizerInjectableDef,
      domSanitizerInjectableDef,
    ];
