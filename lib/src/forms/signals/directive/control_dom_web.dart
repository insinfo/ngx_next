// What the signal forms need from the DOM, in the browser. Port of
// angular/packages/forms/signals/src/directive/select.ts and of the
// `AnimationInputValidityMonitor` of input_validity_monitor.ts.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../../core/application_ref.dart' show CSP_NONCE;
import '../../../core/di/injector.dart';
import 'input_validity_monitor.dart';

/// Whether there is a document whose nodes can be compared and rendered.
const bool hasDom = true;

/// Whether [a] comes after [b] in the document.
bool isAfterInDom(Object a, Object b) =>
    (a as web.Node).compareDocumentPosition(b as web.Node) & web.Node.DOCUMENT_POSITION_PRECEDING != 0;

/// Creates a `MutationObserver` that calls [onMutation] when a relevant
/// mutation of the `<option>`s of [select] is observed, until [destroyRef] is
/// destroyed.
void observeSelectMutations(Object select, void Function() onMutation, DestroyRef destroyRef) {
  // Observing mutations is best-effort.
  if (!globalContext.has('MutationObserver')) return;

  // The browser calls the observer in the root zone.
  final notify = Zone.current.bindCallbackGuarded(onMutation);
  final observer = web.MutationObserver((JSArray<web.MutationRecord> mutations, web.MutationObserver _) {
    if (mutations.toDart.any(_isRelevantSelectMutation)) notify();
  }.toJS);
  observer.observe(
      select as web.Node,
      web.MutationObserverInit(
          attributes: true,
          attributeFilter: ['value'.toJS].toJS,
          // An `<option>` with no explicit `value` uses its text content as
          // its value.
          characterData: true,
          childList: true,
          subtree: true));
  destroyRef.onDestroy(() => observer.disconnect());
}

/// Whether a mutation is relevant for resyncing a `<select>`:
/// - Non comment nodes were added to / removed from the select
/// - The text of an option without a value attribute changed
/// - The value attribute of an option changed.
bool _isRelevantSelectMutation(web.MutationRecord mutation) {
  switch (mutation.type) {
    case 'childList':
      return _hasNonComment(mutation.addedNodes) || _hasNonComment(mutation.removedNodes);
    case 'characterData':
      if (_isComment(mutation.target)) return false;
      // The target is the text node. Its option is the parent or a further
      // ancestor: `<option>{{ x }}</option>` or
      // `<option><span>{{ x }}</span></option>`.
      final option = mutation.target.parentElement?.closest('option');
      return option != null && !option.hasAttribute('value');
    case 'attributes':
      return (mutation.target as web.Element).tagName == 'OPTION';
  }
  return false;
}

bool _isComment(web.Node node) => node.nodeType == web.Node.COMMENT_NODE;

bool _hasNonComment(web.NodeList nodes) {
  for (var i = 0; i < nodes.length; i++) {
    if (!_isComment(nodes.item(i)!)) return true;
  }
  return false;
}

InputValidityMonitor createInputValidityMonitor() => AnimationInputValidityMonitor();

@JS('WeakMap')
extension type _WeakMap._(JSObject _) implements JSObject {
  external _WeakMap();
  external JSAny? get(JSObject key);
  external bool has(JSObject key);
  external void set(JSObject key, JSAny? value);
}

/// The [InputValidityMonitor] of the browser.
class AnimationInputValidityMonitor implements InputValidityMonitor, OnDestroy {
  final String? _cspNonce = inject<String?>(CSP_NONCE, optional: true);

  /// The `<style>` element of each `Document` or `ShadowRoot`.
  final _WeakMap _injectedStyles = _WeakMap();

  @override
  void watchValidity(DestroyRef destroyRef, Object element, void Function() callback) {
    final target = element as web.Element;
    final rootNode = target.getRootNode();
    if (!_injectedStyles.has(rootNode)) {
      _injectedStyles.set(rootNode, _createAnimationStyle(rootNode));
    }

    final notify = Zone.current.bindCallbackGuarded(callback);
    final onAnimationStart = (web.Event event) {
      final name = (event as web.AnimationEvent).animationName;
      if (name == 'ng-valid' || name == 'ng-invalid') notify();
    }.toJS;
    target.addEventListener('animationstart', onAnimationStart);
    destroyRef.onDestroy(() => target.removeEventListener('animationstart', onAnimationStart));
  }

  @override
  bool isBadInput(Object element) {
    final validity = (element as JSObject).getProperty<JSObject?>('validity'.toJS);
    return validity?.getProperty<JSBoolean?>('badInput'.toJS)?.toDart ?? false;
  }

  web.Element _createAnimationStyle(web.Node rootNode) {
    final element = web.document.createElement('style') as web.HTMLStyleElement;
    final nonce = _cspNonce;
    if (nonce != null) element.nonce = nonce;
    element.textContent = '''
      @keyframes ng-valid {}
      @keyframes ng-invalid {}
      input:valid, textarea:valid {
        animation: ng-valid 0.001s;
      }
      input:invalid, textarea:invalid {
        animation: ng-invalid 0.001s;
      }
    ''';
    if (rootNode.nodeType == web.Node.DOCUMENT_NODE) {
      (rootNode as web.Document).head?.appendChild(element);
    } else {
      rootNode.appendChild(element);
    }
    return element;
  }

  @override
  void ngOnDestroy() {
    // The styles of the shadow roots go away with them.
    (_injectedStyles.get(web.document) as web.Element?)?.remove();
  }
}
