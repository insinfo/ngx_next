// Port of angular/packages/animations/browser/src/render/web_animations/web_animations_driver.ts.
//
// Browser only (package:web through [WebAnimationsPlayer]): platform-neutral
// code obtains it with `createWebAnimationsDriver()` (create_driver.dart).
import '../../../../core/view/view.dart' show ngDevModeEnabled;
import '../../../animation_metadata.dart';
import '../../../players/animation_player.dart';
import '../../util.dart' as util;
import '../animation_dom.dart';
import '../animation_driver.dart';
import '../shared.dart' as shared;
import '../special_cased_styles.dart';
import 'web_animations_player.dart';

/// Runs animations with the Web Animations API (`Element.animate`), the
/// driver installed by `provideAnimations()` in the browser.
class WebAnimationsDriver extends AnimationDriver {
  /// [dom] defaults to the platform's [AnimationDom] (the browser DOM).
  WebAnimationsDriver([AnimationDom? dom]) : dom = dom ?? AnimationDom.platform;

  @override
  final AnimationDom dom;

  @override
  bool validateStyleProperty(String prop) {
    // Actual validation in dev mode only; a no-op in prod mode.
    if (ngDevModeEnabled) return shared.validateStyleProperty(dom, prop);
    return true;
  }

  @override
  bool validateAnimatableStyleProperty(String prop) {
    // Actual validation in dev mode only; a no-op in prod mode.
    if (ngDevModeEnabled) {
      final cssProp = util.camelCaseToDashCase(prop);
      return shared.validateWebAnimatableStyleProperty(cssProp);
    }
    return true;
  }

  @override
  bool containsElement(Object elm1, Object elm2) => shared.containsElement(dom, elm1, elm2);

  @override
  Object? getParentElement(Object element) => shared.getParentElement(dom, element);

  @override
  List<Object> query(Object element, String selector, bool multi) => shared.invokeQuery(dom, element, selector, multi);

  /// The computed style of [prop] ([defaultValue] is ignored, as in
  /// Angular).
  @override
  String computeStyle(Object element, String prop, [String? defaultValue]) => util.computeStyle(dom, element, prop);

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
    final fill = delay == 0 ? 'both' : 'forwards';
    final playerOptions = <String, Object>{'duration': duration, 'delay': delay, 'fill': fill};
    // No null/empty easing: some browsers reject it (#9752).
    if (easing != null && easing.isNotEmpty) playerOptions['easing'] = easing;

    final previousStyles = <String, Object>{};
    if (util.allowPreviousPlayerStylesMerge(duration, delay)) {
      for (final player in previousPlayers) {
        if (player is WebAnimationsPlayer) previousStyles.addAll(player.currentSnapshot);
      }
    }

    var kfs = [for (final styles in util.normalizeKeyframes(keyframes)) Map<String, Object>.of(styles)];
    kfs = util.balancePreviousStylesIntoKeyframes(dom, element, kfs, previousStyles);
    final specialStyles = packageNonAnimatableStyles(dom, element, kfs);
    return WebAnimationsPlayer(element, kfs, playerOptions, specialStyles, dom);
  }
}
