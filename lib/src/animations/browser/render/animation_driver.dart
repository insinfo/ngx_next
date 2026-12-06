// Port of angular/packages/animations/browser/src/render/animation_driver.ts.
import '../../animation_metadata.dart';
import '../../players/animation_player.dart';
import 'animation_dom.dart';
import 'shared.dart' as shared;

/// Runs the keyframe animations built by the animation engine on the
/// platform (the Web Animations driver in the browser, [NoopAnimationDriver]
/// on the server or when animations are disabled).
///
/// Elements are opaque platform nodes (`Object`).
abstract class AnimationDriver {
  const AnimationDriver();

  /// Use the [NoopAnimationDriver] class.
  @Deprecated('Use the NoopAnimationDriver class.')
  static final AnimationDriver noop = NoopAnimationDriver();

  /// ngx addition: the node operations of the platform the driver animates
  /// (Angular's engine and drivers access DOM nodes directly; ngx nodes are
  /// opaque, see [AnimationDom]). The animation engine uses it for every
  /// node access (classes, styles, expando data).
  AnimationDom get dom;

  bool validateStyleProperty(String prop);

  /// Whether [prop] (camelCase) can be animated with keyframes. Angular's
  /// optional `validateAnimatableStyleProperty?` member: drivers without the
  /// check accept every property (the default).
  bool validateAnimatableStyleProperty(String prop) => true;

  bool containsElement(Object elm1, Object elm2);

  /// Obtains the parent element, if any. `null` is returned if the element
  /// does not have a parent.
  Object? getParentElement(Object element);

  List<Object> query(Object element, String selector, bool multi);

  String computeStyle(Object element, String prop, [String? defaultValue]);

  AnimationPlayer animate(
    Object element,
    List<StyleDataMap> keyframes,
    num duration,
    num delay, [
    String? easing,
    List<AnimationPlayer> previousPlayers = const [],
    bool? scrubberAccessRequested,
  ]);
}

/// `AnimationDriver` implementation for Noop animations.
class NoopAnimationDriver extends AnimationDriver {
  NoopAnimationDriver([AnimationDom? dom]) : dom = dom ?? AnimationDom.platform;

  @override
  final AnimationDom dom;

  /// Returns whether `prop` is a valid CSS property.
  @override
  bool validateStyleProperty(String prop) => shared.validateStyleProperty(dom, prop);

  /// Returns whether elm1 contains elm2.
  @override
  bool containsElement(Object elm1, Object elm2) => shared.containsElement(dom, elm1, elm2);

  /// Returns the parent of the given element or `null` if the element is the
  /// `document`.
  @override
  Object? getParentElement(Object element) => shared.getParentElement(dom, element);

  /// Returns the result of the query selector on the element. The array will
  /// contain up to 1 item if `multi` is `false`.
  @override
  List<Object> query(Object element, String selector, bool multi) => shared.invokeQuery(dom, element, selector, multi);

  /// Returns the `defaultValue` or empty string.
  @override
  String computeStyle(Object element, String prop, [String? defaultValue]) => defaultValue ?? '';

  /// Returns a [NoopAnimationPlayer].
  @override
  AnimationPlayer animate(
    Object element,
    List<StyleDataMap> keyframes,
    num duration,
    num delay, [
    String? easing,
    List<AnimationPlayer> previousPlayers = const [],
    bool? scrubberAccessRequested,
  ]) {
    return NoopAnimationPlayer(duration, delay);
  }
}
