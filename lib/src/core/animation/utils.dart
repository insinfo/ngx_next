// Port of angular/packages/core/src/animation/utils.ts.
import '../../common/errors.dart' show RuntimeError;
import '../render/renderer.dart';
import '../signals/api.dart' show Signal;
import '../view/view.dart';
import 'interfaces.dart';
import 'longest_animation.dart';
import 'platform.dart';

const num _animationDurationToleranceMs = 1;

/// Angular's `RuntimeErrorCode.ANIMATE_INVALID_VALUE`.
const int animateInvalidValueErrorCode = 650;

/// Whether `animate.enter` / `animate.leave` are disabled for [view]
/// ([ANIMATIONS_DISABLED]).
bool areAnimationsDisabled(View view) =>
    view.injector.get<bool?>(ANIMATIONS_DISABLED, optional: true) ?? false;

/// Asserts a value is an animation value: a string of CSS classes (or a
/// list, or a function returning them) or an animation function.
void assertAnimationTypes(Object? value, String instruction) {
  if (value == null || (value is! String && value is! Function && value is! List)) {
    throw RuntimeError(animateInvalidValueErrorCode,
        "'$instruction' value must be a string of CSS classes or an animation function, got $value");
  }
}

/// Asserts [nativeElement] is an element node.
void assertElementNodes(NativeAnimationPlatform platform, Object nativeElement, String instruction) {
  if (!platform.isElementNode(nativeElement)) {
    throw RuntimeError(animateInvalidValueErrorCode, "'$instruction' can only be used on an element node, got $nativeElement");
  }
}

/// Composition (`animate.enter` on an element and in a host binding): the
/// classes and cleanups of every enter animation of the element are kept
/// together, so all of them are removed when the longest animation ends.
void trackEnterClasses(
    NativeAnimationPlatform platform, Object el, List<String> classList, List<void Function()> cleanupFns) {
  final state = platform.stateOf(el, create: true)!;
  final existing = state.enterClassList;
  if (existing != null) {
    existing.addAll(classList);
    state.enterCleanupFns!.addAll(cleanupFns);
  } else {
    state
      ..enterClassList = List<String>.of(classList)
      ..enterCleanupFns = cleanupFns;
  }
}

/// Runs the enter cleanups of [element] and forgets its enter data.
void cleanupEnterClassData(NativeAnimationPlatform platform, Object element) {
  final state = platform.stateOf(element);
  if (state == null) return;
  final fns = state.enterCleanupFns;
  if (fns != null) {
    state
      ..enterClassList = null
      ..enterCleanupFns = null;
    for (final fn in fns) {
      fn();
    }
  }
  state.longest = null;
}

void noOpAnimationComplete() {}

/// A node animating away, with the view declaring its template (to tell
/// two instances of a template apart from the same view re-rendered).
class _LeavingNode {
  _LeavingNode(this.el, this.declarationView);
  final Object el;
  final View? declarationView;
}

/// Nodes animating away, by template node key (Angular keys them by TNode).
/// Prevents duplicates when nodes of `@if` / `@for` are toggled quickly.
final Map<Object, List<_LeavingNode>> _leavingNodes = {};

/// The nodes whose removal waits for their leave animations, for tests.
int get debugLeavingNodesCount => _leavingNodes.values.fold(0, (count, nodes) => count + nodes.length);

/// The view declaring the template [view] was created from (Angular's
/// `lView[DECLARATION_VIEW] ?? lView`).
View? _declarationView(View? view) {
  if (view == null) return null;
  if (view is EmbeddedView) return view.declaration;
  return view;
}

/// Forgets [el] as leaving node of [nodeKey].
void clearLeavingNodes(NativeAnimationPlatform platform, Object nodeKey, Object el) {
  final nodes = _leavingNodes[nodeKey];
  if (nodes == null) return;
  nodes.removeWhere((n) => platform.isSameNode(n.el, el));
  if (nodes.isEmpty) _leavingNodes.remove(nodeKey);
}

/// When a node enters while another instance of its template node is still
/// animating away, ends the former's animation and removes it right away
/// (port of `cancelLeavingNodes`). Leaving elements in the same parent are
/// left alone unless they are the entering node itself or its previous
/// sibling.
void cancelLeavingNodes(NativeAnimationPlatform platform, Object nodeKey, Object newElement, View? newView) {
  final nodes = _leavingNodes[nodeKey];
  if (nodes == null || nodes.isEmpty) return;
  final newParent = platform.parentNode(newElement);
  final prevSibling = platform.previousSibling(newElement);
  final newDeclarationView = _declarationView(newView);
  for (var i = nodes.length - 1; i >= 0; i--) {
    final leavingEl = nodes[i].el;
    final leavingDeclarationView = nodes[i].declarationView;
    final leavingParent = platform.parentNode(leavingEl);
    if (platform.isSameNode(leavingEl, newElement)) {
      // The node is moved (e.g. drag-and-drop reordering): cancel its leave
      // animation and keep it in the DOM.
      nodes.removeAt(i);
      platform.stateOf(leavingEl, create: true)!.reused = true;
      platform.dispatchCancel(leavingEl);
    } else if (prevSibling != null && platform.isSameNode(leavingEl, prevSibling)) {
      // New elements are inserted where the leaving one was (before the
      // container anchor): @if toggling and same-container toggling.
      nodes.removeAt(i);
      platform
        ..dispatchCancel(leavingEl)
        ..removeNode(leavingEl);
    } else if (leavingParent != null && newParent != null && !platform.isSameNode(leavingParent, newParent)) {
      // In a different parent: only the same logical view re-rendered into
      // a new container is de-duplicated; distinct instances of the template
      // finish their leave animation.
      final sameLogicalView = newDeclarationView == null ||
          leavingDeclarationView == null ||
          identical(newDeclarationView, leavingDeclarationView);
      if (sameLogicalView) {
        nodes.removeAt(i);
        platform
          ..dispatchCancel(leavingEl)
          ..removeNode(leavingEl);
      }
    }
  }
  if (nodes.isEmpty) _leavingNodes.remove(nodeKey);
}

/// Tracks [el] as leaving node of [nodeKey], so a new instance entering
/// while it animates away can cancel it.
void trackLeavingNodes(NativeAnimationPlatform platform, Object nodeKey, Object el, [View? view]) {
  final declarationView = _declarationView(view);
  final nodes = _leavingNodes[nodeKey];
  if (nodes != null) {
    if (!nodes.any((n) => platform.isSameNode(n.el, el))) nodes.add(_LeavingNode(el, declarationView));
  } else {
    _leavingNodes[nodeKey] = [_LeavingNode(el, declarationView)];
  }
}

/// The enter animations of [view]'s nodes.
Map<Object, EnterNodeAnimations> getViewEnterAnimations(View view) =>
    (view.animationData ??= ViewAnimationData()).enter ??= <Object, EnterNodeAnimations>{};

/// The leave animations of [view]'s nodes.
Map<Object, LeaveNodeAnimations> getViewLeaveAnimations(View view) =>
    (view.animationData ??= ViewAnimationData()).leave ??= <Object, LeaveNodeAnimations>{};

/// The template node of [element], a node of [view] with leave animations
/// (Angular's `TNode`), shared by the instances of the template: the class of
/// the view, which is per template, and the position of the node among those
/// registered, which is the same each time the view is created. All the
/// animations of an element, of its template and of host bindings, share it.
Object leaveNodeKey(View view, Object element) {
  final keys = (view.animationData ??= ViewAnimationData()).leaveNodeKeys ??= <Object, Object>{};
  return keys[element] ??= _createLeaveNodeKey(view, element, keys.length);
}

Object _createLeaveNodeKey(View view, Object element, int index) {
  // The host bindings of a component register with its own view; its node is
  // one of the template using it.
  if (view is ComponentView<Object?> && (identical(element, view.hostElement) || element == view.hostElement)) {
    final parent = view.parentView;
    return (view.runtimeType, parent.runtimeType, parent?.debugComponents.length);
  }
  return (view.runtimeType, index);
}

/// The list of classes of an animation value (resolving functions).
List<String>? getClassListFromValue(Object? value) {
  var classes = value;
  while (true) {
    if (classes is Signal<Object?>) {
      classes = classes();
    } else if (classes is Function) {
      classes = (classes as Object? Function())();
    } else {
      break;
    }
  }
  if (classes is List) return [for (final c in classes) c.toString()];
  if (classes is String) {
    return [
      for (final k in classes.trim().split(RegExp(r'\s+')))
        if (k.isNotEmpty) k,
    ];
  }
  return null;
}

void removeClasses(Renderer renderer, Object el, List<String> classList) {
  for (final item in classList) {
    renderer.removeClass(el, item);
  }
}

void addClasses(Renderer renderer, Object el, List<String> classList) {
  for (final item in classList) {
    renderer.addClass(el, item);
  }
}

/// Cancels running enter animations of [element], so they do not
/// interfere with its leave animations.
void cancelAnimationsIfRunning(NativeAnimationPlatform platform, Object element, Renderer renderer) {
  if (!platform.supported) return;
  final classList = platform.stateOf(element)?.enterClassList;
  if (classList != null && classList.isNotEmpty && elementHasClassList(platform, element, classList)) {
    removeClasses(renderer, element, classList);
  }
  // Prevent enter animation listeners from firing.
  cleanupEnterClassData(platform, element);
}

bool elementHasClassList(NativeAnimationPlatform platform, Object element, List<String> classList) {
  for (final className in classList) {
    if (platform.hasClass(element, className)) return true;
  }
  return false;
}

/// Whether [event] ends the longest animation of [nativeElement] (as
/// determined earlier and kept in its state).
bool isLongestAnimation(NativeAnimationPlatform platform, NativeAnimationEvent event, Object nativeElement) {
  final longestAnimation = platform.stateOf(nativeElement)?.longest;
  // Without a record of the longest animation, do not block the event.
  if (longestAnimation == null) return true;
  if (!platform.isSameNode(nativeElement, event.target)) return false;
  // Distinct CSS animations can share a name: compare the event animation's
  // duration when the browser exposes it.
  final eventAnimation = event.animation;
  if (eventAnimation != null) {
    final eventAnimationDuration = getAnimationDuration(eventAnimation);
    // CSSOM rounds serialized times while Web Animations keeps more
    // precision: only reject events shorter by more than the tolerance.
    if (eventAnimationDuration != null &&
        eventAnimationDuration + _animationDurationToleranceMs < longestAnimation.duration) {
      return false;
    }
  }
  // Fall back to names for older browsers.
  if (longestAnimation.animationName != null) {
    return event.animationName == longestAnimation.animationName;
  }
  if (longestAnimation.propertyName != null) {
    return longestAnimation.propertyName == 'all' || event.propertyName == longestAnimation.propertyName;
  }
  return false;
}

void cleanupAfterLeaveAnimations(List<void Function()>? resolvers, List<void Function()> cleanupFns) {
  if (resolvers != null) {
    for (final fn in List<void Function()>.of(resolvers)) {
      fn();
    }
  }
  for (final fn in List<void Function()>.of(cleanupFns)) {
    fn();
  }
}

void clearViewNodeAnimationResolvers(View view, Object element) {
  final nodeAnimations = view.animationData?.leave?[element];
  if (nodeAnimations != null) nodeAnimations.resolvers = null;
}

void leaveAnimationFunctionCleanup(NativeAnimationPlatform platform, View view, Object nodeKey, Object nativeElement,
    List<void Function()>? resolvers, List<void Function()> cleanupFns) {
  clearLeavingNodes(platform, nodeKey, nativeElement);
  cleanupAfterLeaveAnimations(resolvers, cleanupFns);
  clearViewNodeAnimationResolvers(view, nativeElement);
}
