// Browser services of the DevTools backend: element inspector, highlight
// overlays, console references and console logging.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../../core/debug/debug.dart';
import '../../../platform/browser/debug_global_utils.dart' show toJsDebugValue;
import '../../protocol/messages.dart' show ElementPosition;
import '../directive_forest.dart';
import '../host.dart';

class BrowserDevToolsHost extends DevToolsHost {
  BrowserDevToolsHost({required this.directiveIdOf});

  /// DevTools id of a directive/component instance.
  final int? Function(Object directive) directiveIdOf;

  web.HTMLElement? _overlay;
  JSFunction? _mouseOver;
  JSFunction? _click;
  JSFunction? _mouseOut;
  ({Object? directive, web.Element? host}) _selected = (directive: null, host: null);
  final List<({ComponentTreeNode node, ElementPosition position})> _consoleNodes = [];

  @override
  bool isCustomElement(Object element) {
    final el = element as web.Node;
    if (el.nodeType != 1) return false;
    final name = (el as web.Element).tagName.toLowerCase();
    return name.contains('-') && web.window.customElements.get(name) != null;
  }

  @override
  void log(String level, Object? message, [List<Object?> extra = const []]) {
    final args = [toJsDebugValue(message), for (final e in extra) toJsDebugValue(e)];
    final console = globalContext['console'] as JSObject;
    console.callMethodVarArgs(level.toJS, args);
  }

  @override
  void consoleLog(Object? value, {String? group}) {
    if (group != null) web.console.group(group.toJS);
    if (value is Map) {
      value.forEach((k, v) => log('log', '$k:', [v]));
    } else {
      web.console.log(toJsDebugValue(value));
    }
    if (group != null) web.console.groupEnd();
  }

  // ----- inspector (component-inspector.ts) -----

  /// The closest element with a component or directive (Angular's
  /// `findDirectiveAndHost`).
  ({Object? directive, web.Element? host}) _findDirectiveAndHost(web.Node? el) {
    while (el != null) {
      if (el.nodeType == 1) {
        final component = getComponent(el);
        if (component != null) return (directive: component, host: el as web.Element);
        final directive = getDirectives(el).firstOrNull;
        if (directive != null) return (directive: directive, host: el as web.Element);
      }
      el = el.parentElement;
    }
    return (directive: null, host: null);
  }

  @override
  void startInspecting(ComponentInspectorOptions options) {
    stopInspecting();
    void cancel(web.Event e) {
      e.stopImmediatePropagation();
      e.preventDefault();
      options.onComponentLeave();
    }

    _mouseOver = ((web.MouseEvent e) {
      cancel(e);
      final target = e.target;
      if (target != null && (target as JSObject).instanceOfString('Node')) {
        _selected = _findDirectiveAndHost(target as web.Node);
      }
      removeAllHighlights();
      final directive = _selected.directive;
      final host = _selected.host;
      if (directive != null && host != null) {
        highlight(host, debugClassNameOf(directive));
        final id = directiveIdOf(directive);
        if (id != null) options.onComponentEnter(id);
      }
    }).toJS;
    _click = ((web.MouseEvent e) {
      e.stopImmediatePropagation();
      e.preventDefault();
      final directive = _selected.directive;
      if (directive != null && _selected.host != null) {
        final id = directiveIdOf(directive);
        if (id != null) options.onComponentSelect(id);
      }
    }).toJS;
    _mouseOut = ((web.MouseEvent e) => cancel(e)).toJS;
    web.window.addEventListener('mouseover', _mouseOver, true.toJS);
    web.window.addEventListener('click', _click, true.toJS);
    web.window.addEventListener('mouseout', _mouseOut, true.toJS);
  }

  @override
  void stopInspecting() {
    if (_mouseOver != null) web.window.removeEventListener('mouseover', _mouseOver, true.toJS);
    if (_click != null) web.window.removeEventListener('click', _click, true.toJS);
    if (_mouseOut != null) web.window.removeEventListener('mouseout', _mouseOut, true.toJS);
    _mouseOver = _click = _mouseOut = null;
    removeAllHighlights();
  }

  // ----- highlighter (shared/highlighter) -----

  @override
  void highlight(Object element, String label) {
    // TODO(ngx): Angular draws overlays on a canvas with typed templates
    // (hydration/change-detection highlights); ngx uses one DOM overlay for
    // the inspect-element highlight only.
    removeAllHighlights();
    final el = element as web.Element;
    final rect = el.getBoundingClientRect();
    final overlay = web.document.createElement('div') as web.HTMLElement;
    overlay.setAttribute('data-ngx-devtools-overlay', '');
    overlay.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;box-sizing:border-box;'
        'background:rgba(104,182,255,0.35);border:1px solid rgb(104,182,255);'
        'left:${rect.left}px;top:${rect.top}px;width:${rect.width}px;height:${rect.height}px;';
    final tip = web.document.createElement('div') as web.HTMLElement;
    final below = rect.top < 24;
    tip.style.cssText = 'position:absolute;${below ? 'top:100%' : 'bottom:100%'};right:0;white-space:nowrap;'
        'font:12px/18px monospace;padding:0 6px;color:#fff;background:#3f51b5;border-radius:3px;';
    tip.textContent = '<$label> ${rect.width.round()} × ${rect.height.round()}';
    overlay.appendChild(tip);
    (web.document.body ?? web.document.documentElement)?.appendChild(overlay);
    _overlay = overlay;
  }

  @override
  void removeAllHighlights() {
    _overlay?.remove();
    _overlay = null;
  }

  // ----- console references (console/set-console-reference.ts) -----

  @override
  void setConsoleReference(ComponentTreeNode? node, ElementPosition position) {
    if (node == null) return;
    final found = _consoleNodes.indexWhere((n) => _sameList(n.position, position));
    if (found != -1) {
      _consoleNodes.removeAt(found);
    } else if (_consoleNodes.length == 5) {
      _consoleNodes.removeLast();
    }
    _consoleNodes.insert(0, (node: node, position: position));
    final objectCtor = globalContext['Object'] as JSObject;
    for (var i = 0; i < _consoleNodes.length; i++) {
      final n = _consoleNodes[i].node;
      final descriptor = JSObject()
        ..['configurable'] = true.toJS
        ..['get'] = (() => toJsDebugValue(n.component?.instance ?? n.nativeElement)).toJS;
      objectCtor.callMethod('defineProperty'.toJS, web.window, '\$ng$i'.toJS, descriptor);
    }
  }

  static bool _sameList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
