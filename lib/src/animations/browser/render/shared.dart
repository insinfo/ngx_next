// Port of angular/packages/animations/browser/src/render/shared.ts.
//
// Helpers that touch DOM nodes take the [AnimationDom] of the driver; pure
// helpers stay pure.
import '../../animation_event.dart';
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../../players/animation_group_player.dart';
import '../../players/animation_player.dart';
import '../dsl/style_normalization/animation_style_normalizer.dart';
import '../error_helpers.dart';
import 'animation_dom.dart';
import 'web_animations/animatable_props_set.dart';

AnimationPlayer optimizeGroupPlayer(List<AnimationPlayer> players) {
  switch (players.length) {
    case 0:
      return NoopAnimationPlayer();
    case 1:
      return players[0];
    default:
      return AnimationGroupPlayer(players);
  }
}

/// Normalizes the property names and values of [keyframes] with
/// [normalizer], replacing [PRE_STYLE] (`'!'`) and [AUTO_STYLE] (`'*'`)
/// values with [preStyles] and [postStyles]; keyframes sharing an offset are
/// merged.
///
/// A pre/post style missing from [preStyles]/[postStyles] becomes `''`
/// (Angular stores `undefined`, which the browser ignores as an invalid
/// keyframe value).
List<StyleDataMap> normalizeKeyframes(AnimationStyleNormalizer normalizer, List<StyleDataMap> keyframes,
    [StyleDataMap? preStyles, StyleDataMap? postStyles]) {
  preStyles ??= <String, Object>{};
  postStyles ??= <String, Object>{};
  final errors = <RuntimeError>[];
  final normalizedKeyframes = <StyleDataMap>[];
  Object? previousOffset = -1;
  StyleDataMap? previousKeyframe;
  for (final kf in keyframes) {
    final offset = kf['offset'];
    final isSameOffset = offset == previousOffset;
    final normalizedKeyframe = (isSameOffset ? previousKeyframe : null) ?? <String, Object>{};
    kf.forEach((prop, val) {
      var normalizedProp = prop;
      var normalizedValue = val;
      if (prop != 'offset') {
        normalizedProp = normalizer.normalizePropertyName(normalizedProp, errors);
        if (normalizedValue == PRE_STYLE) {
          normalizedValue = preStyles![prop] ?? '';
        } else if (normalizedValue == AUTO_STYLE) {
          normalizedValue = postStyles![prop] ?? '';
        } else {
          normalizedValue = normalizer.normalizeStyleValue(prop, normalizedProp, normalizedValue, errors);
        }
      }
      normalizedKeyframe[normalizedProp] = normalizedValue;
    });
    if (!isSameOffset) {
      normalizedKeyframes.add(normalizedKeyframe);
    }
    previousKeyframe = normalizedKeyframe;
    previousOffset = offset;
  }
  if (errors.isNotEmpty) {
    throw animationFailed(errors);
  }

  return normalizedKeyframes;
}

/// Registers [callback] for the [eventName] phase (`'start'`, `'done'` or
/// `'destroy'`) of [player], with a copy of [event] for that phase.
void listenOnPlayer(
    AnimationPlayer player, String eventName, AnimationEvent? event, void Function(AnimationEvent? event) callback) {
  switch (eventName) {
    case 'start':
      player.onStart(() => callback(event != null ? copyAnimationEvent(event, 'start', player) : null));
    case 'done':
      player.onDone(() => callback(event != null ? copyAnimationEvent(event, 'done', player) : null));
    case 'destroy':
      player.onDestroy(() => callback(event != null ? copyAnimationEvent(event, 'destroy', player) : null));
  }
}

AnimationEvent copyAnimationEvent(AnimationEvent e, String phaseName, AnimationPlayer player) {
  final totalTime = player.totalTime;
  final disabled = player.disabled;
  final event = makeAnimationEvent(
    e.element,
    e.triggerName,
    e.fromState,
    e.toState,
    phaseName.isNotEmpty ? phaseName : e.phaseName,
    totalTime,
    disabled,
  );
  final data = e.internalData;
  if (data != null) {
    event.internalData = data;
  }
  return event;
}

AnimationEvent makeAnimationEvent(Object? element, String triggerName, Object? fromState, Object? toState,
    [String phaseName = '', num totalTime = 0, bool? disabled]) {
  return AnimationEvent(
    element: element,
    triggerName: triggerName,
    fromState: fromState,
    toState: toState,
    phaseName: phaseName,
    totalTime: totalTime,
    disabled: disabled ?? false,
  );
}

/// Returns `map[key]`, first storing [defaultValue] when there is no value.
V getOrSetDefaultValue<K, V>(Map<K, V> map, K key, V defaultValue) {
  var value = map[key];
  if (value == null) {
    map[key] = value = defaultValue;
  }
  return value as V;
}

/// Splits a timeline command (`'@id:action'`) into `(id, action)`.
(String, String) parseTimelineCommand(String command) {
  final separatorPos = command.indexOf(':');
  final id = command.substring(1, separatorPos);
  final action = command.substring(separatorPos + 1);
  return (id, action);
}

/// The parent node of [element] (or the host of a shadow root), or null when
/// it is the document element.
Object? getParentElement(AnimationDom dom, Object element) {
  final parent = dom.parentNode(element); // consider host to support shadow DOM
  if (parent != null && dom.isDocumentElement(parent)) {
    return null;
  }
  return parent;
}

/// Whether [prop] (camelCase) is a CSS property supported by the platform
/// (Angular checks `prop in document.body.style`, with the `Webkit`
/// fallback; the check is delegated to [AnimationDom.validateStyleProperty]).
bool validateStyleProperty(AnimationDom dom, String prop) => dom.validateStyleProperty(prop);

bool validateWebAnimatableStyleProperty(String prop) => animatablePropSet.contains(prop);

/// `document.body` of [document] (Angular reads the global document).
Object? getBodyNode(AnimationDom dom, Object? document) => document != null ? dom.bodyOf(document) : null;

/// Whether [elm1] contains [elm2] (or is [elm2]).
bool containsElement(AnimationDom dom, Object elm1, Object? elm2) {
  while (elm2 != null) {
    if (dom.isSameNode(elm2, elm1)) {
      return true;
    }
    elm2 = getParentElement(dom, elm2);
  }
  return false;
}

List<Object> invokeQuery(AnimationDom dom, Object element, String selector, bool multi) {
  if (multi) {
    return dom.querySelectorAll(element, selector);
  }
  final elem = dom.querySelector(element, selector);
  return elem != null ? [elem] : [];
}

final RegExp _camelCaseRegexp = RegExp('([a-z])([A-Z])');

StyleDataMap hypenatePropsKeys(StyleDataMap original) {
  final newMap = <String, Object>{};
  original.forEach((prop, val) {
    final newProp = prop.replaceAllMapped(_camelCaseRegexp, (m) => '${m[1]}-${m[2]}');
    newMap[newProp] = val;
  });
  return newMap;
}
