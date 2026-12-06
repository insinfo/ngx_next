// Port of angular/packages/animations/browser/src/render/transition_animation_engine.ts.
//
// Angular reads and writes DOM nodes directly (`element.classList`,
// `element.style.display`, `node.parentNode`, `node.nodeType`,
// `element.childElementCount` and the `element[REMOVAL_FLAG]` expando); here
// every node access goes through the [AnimationDom] of the driver.
//
// Angular iterates arrays with `Array.prototype.forEach` while callbacks
// (player `onDone` handlers) splice the same arrays; [_jsForEach] keeps those
// JavaScript semantics where it matters instead of throwing a
// `ConcurrentModificationError`.
import 'dart:async';

import '../../../common/util/js.dart' show jsStrictEquals, jsTruthy;
import '../../animation_event.dart';
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../../players/animation_group_player.dart';
import '../../players/animation_player.dart';
import '../dsl/animation_timeline_instruction.dart';
import '../dsl/animation_transition_factory.dart';
import '../dsl/animation_transition_instruction.dart';
import '../dsl/animation_trigger.dart';
import '../dsl/element_instruction_map.dart';
import '../dsl/style_normalization/animation_style_normalizer.dart';
import '../error_helpers.dart';
import '../util.dart'
    show
        ENTER_CLASSNAME,
        LEAVE_CLASSNAME,
        MutableAnimationOptions,
        NG_ANIMATING_CLASSNAME,
        NG_ANIMATING_SELECTOR,
        NG_TRIGGER_CLASSNAME,
        NG_TRIGGER_SELECTOR,
        eraseStyles,
        setStyles;
import 'animation_dom.dart';
import 'animation_driver.dart';
import 'shared.dart';

const String QUEUED_CLASSNAME = 'ng-animate-queued';
const String QUEUED_SELECTOR = '.ng-animate-queued';
const String DISABLED_CLASSNAME = 'ng-animate-disabled';
const String DISABLED_SELECTOR = '.ng-animate-disabled';
const String STAR_CLASSNAME = 'ng-star-inserted';
const String STAR_SELECTOR = '.ng-star-inserted';

const List<TransitionAnimationPlayer> _emptyPlayerArray = <TransitionAnimationPlayer>[];

final ElementAnimationState _nullRemovalState = ElementAnimationState(
  namespaceId: '',
  setForRemoval: false,
  setForMove: false,
  hasAnimation: false,
  removedBeforeQueried: false,
);

final ElementAnimationState _nullRemovedQueriedState = ElementAnimationState(
  namespaceId: '',
  setForMove: false,
  setForRemoval: false,
  hasAnimation: false,
  removedBeforeQueried: true,
);

/// A listener of a trigger event (`(@trigger.start)` / `(@trigger.done)`).
class TriggerListener {
  TriggerListener(this.name, this.phase, this.callback);

  final String name;
  final String phase;
  final void Function(AnimationEvent? event) callback;
}

/// A transition queued by [AnimationTransitionNamespace.trigger] until the
/// next flush.
class QueueInstruction {
  QueueInstruction({
    required this.element,
    required this.triggerName,
    required this.fromState,
    required this.toState,
    required this.transition,
    required this.player,
    required this.isFallbackTransition,
  });

  final Object element;
  final String triggerName;
  final StateValue fromState;
  final StateValue toState;
  final AnimationTransitionFactory transition;
  final TransitionAnimationPlayer player;
  final bool isFallbackTransition;
}

/// The key of the [ElementAnimationState] stored on removed elements
/// (Angular's `element[REMOVAL_FLAG]` expando, here [AnimationDom.setData]).
const String REMOVAL_FLAG = '__ng_removed';

/// The removal state of an element (stored under [REMOVAL_FLAG]).
class ElementAnimationState {
  ElementAnimationState({
    required this.setForRemoval,
    required this.setForMove,
    required this.hasAnimation,
    required this.namespaceId,
    required this.removedBeforeQueried,
    this.previousTriggersValues,
  });

  /// The removal context (Angular types it as a boolean but stores the
  /// `context` given to `removeNode`, the delegate renderer, which is handed
  /// back to `onRemovalComplete`); `false` once the element is re-inserted.
  /// Truthy (JavaScript semantics) when the element is set for removal.
  Object? setForRemoval;
  bool setForMove;
  bool hasAnimation;
  String namespaceId;
  bool removedBeforeQueried;
  Map<String, Object?>? previousTriggersValues;
}

/// Whether [input] is the `{value, params}` object form of a trigger value
/// (a `Map` with a `'value'` key in Dart; Angular: `Object.hasOwn(input, 'value')`).
bool _isTriggerObject(Object? input) => input is Map && input.containsKey('value');

/// The state of a trigger on an element: the bound value and its options.
class StateValue {
  /// [input] is the value bound to the trigger, or its `{value, params}`
  /// object form (a `Map` with `'value'` and optional `'params'`/`'delay'`
  /// keys).
  StateValue(Object? input, [this.namespaceId = '']) {
    final isObj = _isTriggerObject(input);
    final value = isObj ? (input as Map)['value'] : input;
    this.value = normalizeTriggerValue(value);
    if (isObj) {
      // we drop the value property from options.
      final map = input as Map;
      final params = map['params'];
      options = MutableAnimationOptions(
        delay: map['delay'],
        params: params == null
            ? null
            : params is Map<String, Object?>
                ? params
                : Map<String, Object?>.from(params as Map),
      );
    } else {
      options = MutableAnimationOptions();
    }
    if (options.params == null) {
      options.params = <String, Object?>{};
    }
  }

  /// The trigger value (Angular types it as a string, but it is the bound
  /// value as it is: a string, number, boolean, ... or null).
  Object? value;
  late final MutableAnimationOptions options;
  String namespaceId;

  Map<String, Object?> get params => options.params!;

  void absorbOptions(AnimationOptions options) {
    final newParams = options.params;
    if (newParams != null) {
      final oldParams = this.options.params!;
      newParams.forEach((prop, value) {
        if (oldParams[prop] == null) {
          oldParams[prop] = value;
        }
      });
    }
  }
}

const String VOID_VALUE = 'void';
final StateValue _defaultStateValue = StateValue(VOID_VALUE);

/// The animation namespace of a component (its host element and triggers).
class AnimationTransitionNamespace {
  AnimationTransitionNamespace(this.id, this.hostElement, this._engine) : _hostClassName = 'ng-tns-$id' {
    _engine._dom.addClass(hostElement, _hostClassName);
  }

  final String id;
  final Object hostElement;
  final TransitionAnimationEngine _engine;

  final List<TransitionAnimationPlayer> players = [];

  final Map<String, AnimationTrigger> _triggers = {};
  List<QueueInstruction> _queue = [];

  final Map<Object, List<TriggerListener>> _elementListeners = {};

  final String _hostClassName;

  void Function() listen(Object element, String name, String phase, void Function(AnimationEvent? event) callback) {
    if (!_triggers.containsKey(name)) {
      throw missingTrigger(phase, name);
    }

    if (phase.isEmpty) {
      throw missingEvent(name);
    }

    if (!_isTriggerEventValid(phase)) {
      throw unsupportedTriggerEvent(phase, name);
    }

    final listeners = _elementListeners[element] ??= <TriggerListener>[];
    final data = TriggerListener(name, phase, callback);
    listeners.add(data);

    final triggersWithStates = _engine.statesByElement[element] ??= <String, StateValue>{};
    if (!triggersWithStates.containsKey(name)) {
      final dom = _engine._dom;
      dom.addClass(element, NG_TRIGGER_CLASSNAME);
      dom.addClass(element, '$NG_TRIGGER_CLASSNAME-$name');
      triggersWithStates[name] = _defaultStateValue;
    }

    return () {
      // the event listener is removed AFTER the flush has occurred such
      // that leave animations callbacks can fire (otherwise if the node
      // is removed in between then the listeners would be deregistered)
      _engine.afterFlush(() {
        final index = listeners.indexOf(data);
        if (index >= 0) {
          listeners.removeAt(index);
        }

        if (!_triggers.containsKey(name)) {
          triggersWithStates.remove(name);
        }
      });
    };
  }

  bool register(String name, AnimationTrigger ast) {
    if (_triggers.containsKey(name)) {
      // throw
      return false;
    } else {
      _triggers[name] = ast;
      return true;
    }
  }

  AnimationTrigger _getTrigger(String name) {
    final trigger = _triggers[name];
    if (trigger == null) {
      throw unregisteredTrigger(name);
    }
    return trigger;
  }

  TransitionAnimationPlayer? trigger(Object element, String triggerName, Object? value,
      [bool defaultToFallback = true]) {
    final trigger = _getTrigger(triggerName);
    final player = TransitionAnimationPlayer(id, triggerName, element);
    final dom = _engine._dom;

    var triggersWithStates = _engine.statesByElement[element];
    if (triggersWithStates == null) {
      dom.addClass(element, NG_TRIGGER_CLASSNAME);
      dom.addClass(element, '$NG_TRIGGER_CLASSNAME-$triggerName');
      _engine.statesByElement[element] = triggersWithStates = <String, StateValue>{};
    }

    var fromState = triggersWithStates[triggerName];
    final toState = StateValue(value, id);
    final isObj = _isTriggerObject(value);
    if (!isObj && fromState != null) {
      toState.absorbOptions(fromState.options);
    }

    triggersWithStates[triggerName] = toState;

    fromState ??= _defaultStateValue;

    final isRemoval = jsStrictEquals(toState.value, VOID_VALUE);

    // normally this isn't reached by here, however, if an object expression
    // is passed in then it may be a new object each time. Comparing the value
    // is important since that will stay the same despite there being a new object.
    // The removal arc here is special cased because the same element is triggered
    // twice in the event that it contains animations on the outer/inner portions
    // of the host container
    if (!isRemoval && jsStrictEquals(fromState.value, toState.value)) {
      // this means that despite the value not changing, some inner params
      // have changed which means that the animation final styles need to be applied
      if (!_objEquals(fromState.params, toState.params)) {
        final errors = <RuntimeError>[];
        final fromStyles = trigger.matchStyles(fromState.value, fromState.params, errors);
        final toStyles = trigger.matchStyles(toState.value, toState.params, errors);
        if (errors.isNotEmpty) {
          _engine.reportError(errors);
        } else {
          _engine.afterFlush(() {
            eraseStyles(dom, element, fromStyles);
            setStyles(dom, element, toStyles);
          });
        }
      }
      return null;
    }

    final playersOnElement = _engine.playersByElement[element] ??= <TransitionAnimationPlayer>[];
    _jsForEach(playersOnElement, (TransitionAnimationPlayer player) {
      // only remove the player if it is queued on the EXACT same trigger/namespace
      // we only also deal with queued players here because if the animation has
      // started then we want to keep the player alive until the flush happens
      // (which is where the previousPlayers are passed into the new player)
      if (player.namespaceId == id && player.triggerName == triggerName && player.queued) {
        player.destroy();
      }
    });

    var transition = trigger.matchTransition(fromState.value, toState.value, element, toState.params);
    var isFallbackTransition = false;
    if (transition == null) {
      if (!defaultToFallback) return null;
      transition = trigger.fallbackTransition;
      isFallbackTransition = true;
    }

    _engine.totalQueuedPlayers++;
    _queue.add(QueueInstruction(
      element: element,
      triggerName: triggerName,
      transition: transition,
      fromState: fromState,
      toState: toState,
      player: player,
      isFallbackTransition: isFallbackTransition,
    ));

    if (!isFallbackTransition) {
      dom.addClass(element, QUEUED_CLASSNAME);
      player.onStart(() {
        dom.removeClass(element, QUEUED_CLASSNAME);
      });
    }

    player.onDone(() {
      var index = players.indexOf(player);
      if (index >= 0) {
        players.removeAt(index);
      }

      final elementPlayers = _engine.playersByElement[element];
      if (elementPlayers != null) {
        final index = elementPlayers.indexOf(player);
        if (index >= 0) {
          elementPlayers.removeAt(index);
        }
      }
    });

    players.add(player);
    playersOnElement.add(player);

    return player;
  }

  void deregister(String name) {
    _triggers.remove(name);

    _engine.statesByElement.forEach((element, stateMap) => stateMap.remove(name));

    _elementListeners.updateAll((element, listeners) => [
          for (final entry in listeners)
            if (entry.name != name) entry,
        ]);
  }

  void clearElementCache(Object element) {
    _engine.statesByElement.remove(element);
    _elementListeners.remove(element);
    final elementPlayers = _engine.playersByElement[element];
    if (elementPlayers != null) {
      _jsForEach(elementPlayers, (TransitionAnimationPlayer player) => player.destroy());
      _engine.playersByElement.remove(element);
    }
  }

  void _signalRemovalForInnerTriggers(Object rootElement, Object? context) {
    final engine = _engine;
    final elements = engine.driver.query(rootElement, NG_TRIGGER_SELECTOR, true);

    // emulate a leave animation for all inner nodes within this node.
    // If there are no animations found for any of the nodes then clear the cache
    // for the element.
    for (final elm in elements) {
      // this means that an inner remove() operation has already kicked off
      // the animation on this element...
      if (engine._dom.getData(elm, REMOVAL_FLAG) != null) continue;

      final namespaces = engine.fetchNamespacesByElement(elm);
      if (namespaces.isNotEmpty) {
        for (final ns in namespaces) {
          ns.triggerLeaveAnimation(elm, context, false, true);
        }
      } else {
        clearElementCache(elm);
      }
    }

    // If the child elements were removed along with the parent, their animations might not
    // have completed. Clear all the elements from the cache so we don't end up with a memory leak.
    engine.afterFlushAnimationsDone(() {
      for (final elm in elements) {
        clearElementCache(elm);
      }
    });
  }

  bool triggerLeaveAnimation(Object element, Object? context,
      [bool destroyAfterComplete = false, bool defaultToFallback = true]) {
    final triggerStates = _engine.statesByElement[element];
    final previousTriggersValues = <String, Object?>{};
    if (triggerStates != null) {
      final players = <TransitionAnimationPlayer>[];
      // `trigger` replaces the value of the visited entry (not a structural
      // change of the map).
      triggerStates.forEach((triggerName, state) {
        previousTriggersValues[triggerName] = state.value;
        // this check is here in the event that an element is removed
        // twice (both on the host level and the component level)
        if (_triggers.containsKey(triggerName)) {
          final player = trigger(element, triggerName, VOID_VALUE, defaultToFallback);
          if (player != null) {
            players.add(player);
          }
        }
      });

      if (players.isNotEmpty) {
        _engine.markElementAsRemoved(id, element, true, context, previousTriggersValues);
        if (destroyAfterComplete) {
          optimizeGroupPlayer(players).onDone(() => _engine.processLeaveNode(element));
        }
        return true;
      }
    }
    return false;
  }

  void prepareLeaveAnimationListeners(Object element) {
    final listeners = _elementListeners[element];
    final elementStates = _engine.statesByElement[element];

    // if this statement fails then it means that the element was picked up
    // by an earlier flush (or there are no listeners at all to track the leave).
    if (listeners != null && elementStates != null) {
      final visitedTriggers = <String>{};
      for (final listener in listeners) {
        final triggerName = listener.name;
        if (!visitedTriggers.add(triggerName)) continue;

        final trigger = _triggers[triggerName]!;
        final transition = trigger.fallbackTransition;
        final fromState = elementStates[triggerName] ?? _defaultStateValue;
        final toState = StateValue(VOID_VALUE);
        final player = TransitionAnimationPlayer(id, triggerName, element);

        _engine.totalQueuedPlayers++;
        _queue.add(QueueInstruction(
          element: element,
          triggerName: triggerName,
          transition: transition,
          fromState: fromState,
          toState: toState,
          player: player,
          isFallbackTransition: true,
        ));
      }
    }
  }

  void removeNode(Object element, Object? context) {
    final engine = _engine;
    final dom = engine._dom;
    if (dom.childElementCount(element) != 0) {
      _signalRemovalForInnerTriggers(element, context);
    }

    // this means that a * => VOID animation was detected and kicked off
    if (triggerLeaveAnimation(element, context, true)) return;

    // find the player that is animating and make sure that the
    // removal is delayed until that player has completed
    var containsPotentialParentTransition = false;
    if (engine.totalAnimations != 0) {
      final currentPlayers =
          engine.players.isNotEmpty ? engine.playersByQueriedElement[element] : _emptyPlayerArray;

      // when this `if statement` does not continue forward it means that
      // a previous animation query has selected the current element and
      // is animating it. In this situation want to continue forwards and
      // allow the element to be queued up for animation later.
      if (currentPlayers != null && currentPlayers.isNotEmpty) {
        containsPotentialParentTransition = true;
      } else {
        Object? parent = element;
        while ((parent = dom.parentNode(parent!)) != null) {
          final triggers = engine.statesByElement[parent];
          if (triggers != null) {
            containsPotentialParentTransition = true;
            break;
          }
        }
      }
    }

    // at this stage we know that the element will either get removed
    // during flush or will be picked up by a parent query. Either way
    // we need to fire the listeners for this element when it DOES get
    // removed (once the query parent animation is done or after flush)
    prepareLeaveAnimationListeners(element);

    // whether or not a parent has an animation we need to delay the deferral of the leave
    // operation until we have more information (which we do after flush() has been called)
    if (containsPotentialParentTransition) {
      engine.markElementAsRemoved(id, element, false, context);
    } else {
      final removalFlag = dom.getData(element, REMOVAL_FLAG);
      if (removalFlag == null || identical(removalFlag, _nullRemovalState)) {
        // we do this after the flush has occurred such
        // that the callbacks can be fired
        engine.afterFlush(() => clearElementCache(element));
        engine.destroyInnerAnimations(element);
        engine._onRemovalComplete(element, context);
      }
    }
  }

  void insertNode(Object element, Object? parent) {
    _engine._dom.addClass(element, _hostClassName);
  }

  List<QueueInstruction> drainQueuedTransitions(int microtaskId) {
    final instructions = <QueueInstruction>[];
    for (final entry in _queue) {
      final player = entry.player;
      if (player.destroyed) continue;

      final element = entry.element;
      final listeners = _elementListeners[element];
      if (listeners != null) {
        for (final listener in listeners) {
          if (listener.name == entry.triggerName) {
            final baseEvent = makeAnimationEvent(
              element,
              entry.triggerName,
              entry.fromState.value,
              entry.toState.value,
            );
            baseEvent.internalData = microtaskId;
            listenOnPlayer(entry.player, listener.phase, baseEvent, listener.callback);
          }
        }
      }

      if (player.markedForDestroy) {
        _engine.afterFlush(() {
          // now we can destroy the element properly since the event listeners have
          // been bound to the player
          player.destroy();
        });
      } else {
        instructions.add(entry);
      }
    }

    _queue = [];

    final driver = _engine.driver;
    _jsSort(instructions, (QueueInstruction a, QueueInstruction b) {
      // if depCount == 0 them move to front
      // otherwise if a contains b then move back
      final d0 = a.transition.ast.depCount;
      final d1 = b.transition.ast.depCount;
      if (d0 == 0 || d1 == 0) {
        return d0 - d1;
      }
      return driver.containsElement(a.element, b.element) ? 1 : -1;
    });
    return instructions;
  }

  void destroy(Object? context) {
    _jsForEach(players, (TransitionAnimationPlayer p) => p.destroy());
    _signalRemovalForInnerTriggers(hostElement, context);
  }
}

/// A built transition instruction waiting to be turned into a player.
class QueuedTransition {
  QueuedTransition(this.element, this.instruction, this.player);

  final Object element;
  final AnimationTransitionInstruction instruction;
  final TransitionAnimationPlayer player;
}

/// The engine of the `[@trigger]` state-transition animations.
class TransitionAnimationEngine {
  TransitionAnimationEngine(this.bodyNode, this.driver, this._normalizer) : _dom = driver.dom;

  final List<TransitionAnimationPlayer> players = [];
  final Map<Object, AnimationTransitionNamespace> newHostElements = {};
  final Map<Object, List<TransitionAnimationPlayer>> playersByElement = {};
  final Map<Object, List<TransitionAnimationPlayer>> playersByQueriedElement = {};
  final Map<Object, Map<String, StateValue>> statesByElement = {};
  final Set<Object> disabledNodes = {};

  int totalAnimations = 0;
  int totalQueuedPlayers = 0;

  final Map<String, AnimationTransitionNamespace> _namespaceLookup = {};
  final List<AnimationTransitionNamespace> _namespaceList = [];
  List<void Function()> _flushFns = [];
  List<void Function()> _whenQuietFns = [];

  final Map<Object, AnimationTransitionNamespace> namespacesByHostElement = {};
  final List<Object> collectedEnterElements = [];
  final List<Object> collectedLeaveElements = [];

  /// This method is designed to be overridden by the code that uses this
  /// engine. [context] is the context given to [removeNode] (the delegate
  /// renderer in the animation renderer).
  void Function(Object element, Object? context) onRemovalComplete = _noopRemovalComplete;

  /// Internal.
  void _onRemovalComplete(Object element, Object? context) {
    onRemovalComplete(element, context);
  }

  /// `document.body` (null when there is no document).
  Object? bodyNode;
  final AnimationDriver driver;
  final AnimationStyleNormalizer _normalizer;

  /// The node operations of [driver].
  final AnimationDom _dom;

  List<TransitionAnimationPlayer> get queuedPlayers {
    final players = <TransitionAnimationPlayer>[];
    for (final ns in _namespaceList) {
      for (final player in ns.players) {
        if (player.queued) {
          players.add(player);
        }
      }
    }
    return players;
  }

  AnimationTransitionNamespace createNamespace(String namespaceId, Object hostElement) {
    final ns = AnimationTransitionNamespace(namespaceId, hostElement, this);
    final bodyNode = this.bodyNode;
    if (bodyNode != null && driver.containsElement(bodyNode, hostElement)) {
      _balanceNamespaceList(ns, hostElement);
    } else {
      // defer this later until flush during when the host element has
      // been inserted so that we know exactly where to place it in
      // the namespace list
      newHostElements[hostElement] = ns;

      // given that this host element is a part of the animation code, it
      // may or may not be inserted by a parent node that is of an
      // animation renderer type. If this happens then we can still have
      // access to this item when we query for :enter nodes. If the parent
      // is a renderer then the set data-structure will normalize the entry
      collectEnterElement(hostElement);
    }
    return _namespaceLookup[namespaceId] = ns;
  }

  AnimationTransitionNamespace _balanceNamespaceList(AnimationTransitionNamespace ns, Object hostElement) {
    final namespaceList = _namespaceList;
    final namespacesByHostElement = this.namespacesByHostElement;
    final limit = namespaceList.length - 1;
    if (limit >= 0) {
      var found = false;
      // Find the closest ancestor with an existing namespace so we can then insert `ns` after it,
      // establishing a top-down ordering of namespaces in `this._namespaceList`.
      var ancestor = driver.getParentElement(hostElement);
      while (ancestor != null) {
        final ancestorNs = namespacesByHostElement[ancestor];
        if (ancestorNs != null) {
          // An animation namespace has been registered for this ancestor, so we insert `ns`
          // right after it to establish top-down ordering of animation namespaces.
          final index = namespaceList.indexOf(ancestorNs);
          namespaceList.insert(index + 1, ns);
          found = true;
          break;
        }
        ancestor = driver.getParentElement(ancestor);
      }
      if (!found) {
        // No namespace exists that is an ancestor of `ns`, so `ns` is inserted at the front to
        // ensure that any existing descendants are ordered after `ns`, retaining the desired
        // top-down ordering.
        namespaceList.insert(0, ns);
      }
    } else {
      namespaceList.add(ns);
    }

    namespacesByHostElement[hostElement] = ns;
    return ns;
  }

  AnimationTransitionNamespace register(String namespaceId, Object hostElement) {
    var ns = _namespaceLookup[namespaceId];
    ns ??= createNamespace(namespaceId, hostElement);
    return ns;
  }

  void registerTrigger(String namespaceId, String name, AnimationTrigger trigger) {
    final ns = _namespaceLookup[namespaceId];
    if (ns != null && ns.register(name, trigger)) {
      totalAnimations++;
    }
  }

  void destroy(String namespaceId, Object? context) {
    if (namespaceId.isEmpty) return;
    afterFlush(_noop);

    afterFlushAnimationsDone(() {
      // Angular dereferences the namespace without a check.
      final ns = _fetchNamespace(namespaceId)!;
      namespacesByHostElement.remove(ns.hostElement);
      final index = _namespaceList.indexOf(ns);
      if (index >= 0) {
        _namespaceList.removeAt(index);
      }
      ns.destroy(context);
      _namespaceLookup.remove(namespaceId);
    });
  }

  AnimationTransitionNamespace? _fetchNamespace(String id) => _namespaceLookup[id];

  Set<AnimationTransitionNamespace> fetchNamespacesByElement(Object element) {
    // normally there should only be one namespace per element, however
    // if @triggers are placed on both the component element and then
    // its host element (within the component code) then there will be
    // two namespaces returned. We use a set here to simply deduplicate
    // the namespaces in case (for the reason described above) there are multiple triggers
    final namespaces = <AnimationTransitionNamespace>{};
    final elementStates = statesByElement[element];
    if (elementStates != null) {
      for (final stateValue in elementStates.values) {
        if (stateValue.namespaceId.isNotEmpty) {
          final ns = _fetchNamespace(stateValue.namespaceId);
          if (ns != null) {
            namespaces.add(ns);
          }
        }
      }
    }
    return namespaces;
  }

  bool trigger(String namespaceId, Object? element, String name, Object? value) {
    if (element != null && _dom.isElementNode(element)) {
      final ns = _fetchNamespace(namespaceId);
      if (ns != null) {
        ns.trigger(element, name, value);
        return true;
      }
    }
    return false;
  }

  void insertNode(String namespaceId, Object element, Object? parent, bool insertBefore) {
    if (!_dom.isElementNode(element)) return;

    // special case for when an element is removed and reinserted (move operation)
    // when this occurs we do not want to use the element for deletion later
    final details = _dom.getData(element, REMOVAL_FLAG) as ElementAnimationState?;
    if (details != null && jsTruthy(details.setForRemoval)) {
      details.setForRemoval = false;
      details.setForMove = true;
      final index = collectedLeaveElements.indexOf(element);
      if (index >= 0) {
        collectedLeaveElements.removeAt(index);
      }
    }

    // in the event that the namespaceId is blank then the caller
    // code does not contain any animation code in it, but it is
    // just being called so that the node is marked as being inserted
    if (namespaceId.isNotEmpty) {
      final ns = _fetchNamespace(namespaceId);
      // This if-statement is a workaround for router issue #21947.
      // The router sometimes hits a race condition where while a route
      // is being instantiated a new navigation arrives, triggering leave
      // animation of DOM that has not been fully initialized, until this
      // is resolved, we need to handle the scenario when DOM is not in a
      // consistent state during the animation.
      if (ns != null) {
        ns.insertNode(element, parent);
      }
    }

    // only *directives and host elements are inserted before
    if (insertBefore) {
      collectEnterElement(element);
    }
  }

  void collectEnterElement(Object element) {
    collectedEnterElements.add(element);
  }

  void markElementAsDisabled(Object element, bool value) {
    if (value) {
      if (disabledNodes.add(element)) {
        _dom.addClass(element, DISABLED_CLASSNAME);
      }
    } else if (disabledNodes.remove(element)) {
      _dom.removeClass(element, DISABLED_CLASSNAME);
    }
  }

  void removeNode(String namespaceId, Object element, Object? context) {
    if (_dom.isElementNode(element)) {
      final ns = namespaceId.isNotEmpty ? _fetchNamespace(namespaceId) : null;
      if (ns != null) {
        ns.removeNode(element, context);
      } else {
        markElementAsRemoved(namespaceId, element, false, context);
      }

      final hostNS = namespacesByHostElement[element];
      if (hostNS != null && hostNS.id != namespaceId) {
        hostNS.removeNode(element, context);
      }
    } else {
      _onRemovalComplete(element, context);
    }
  }

  void markElementAsRemoved(String namespaceId, Object element,
      [bool hasAnimation = false, Object? context, Map<String, Object?>? previousTriggersValues]) {
    collectedLeaveElements.add(element);
    _dom.setData(
      element,
      REMOVAL_FLAG,
      ElementAnimationState(
        namespaceId: namespaceId,
        setForRemoval: context,
        setForMove: false,
        hasAnimation: hasAnimation,
        removedBeforeQueried: false,
        previousTriggersValues: previousTriggersValues,
      ),
    );
  }

  void Function() listen(
      String namespaceId, Object element, String name, String phase, void Function(AnimationEvent? event) callback) {
    if (_dom.isElementNode(element)) {
      // Angular dereferences the namespace without a check.
      return _fetchNamespace(namespaceId)!.listen(element, name, phase, callback);
    }
    return _noop;
  }

  AnimationTransitionInstruction _buildInstruction(
    QueueInstruction entry,
    ElementInstructionMap subTimelines,
    String enterClassName,
    String leaveClassName, [
    bool skipBuildAst = false,
  ]) {
    return entry.transition.build(
      driver,
      entry.element,
      entry.fromState.value,
      entry.toState.value,
      enterClassName,
      leaveClassName,
      entry.fromState.options,
      entry.toState.options,
      subTimelines,
      skipBuildAst,
    );
  }

  void destroyInnerAnimations(Object containerElement) {
    var elements = driver.query(containerElement, NG_TRIGGER_SELECTOR, true);
    for (final element in elements) {
      destroyActiveAnimationsForElement(element);
    }

    if (playersByQueriedElement.isEmpty) return;

    elements = driver.query(containerElement, NG_ANIMATING_SELECTOR, true);
    for (final element in elements) {
      finishActiveQueriedAnimationOnElement(element);
    }
  }

  void destroyActiveAnimationsForElement(Object element) {
    final players = playersByElement[element];
    if (players != null) {
      _jsForEach(players, (TransitionAnimationPlayer player) {
        // special case for when an element is set for destruction, but hasn't started.
        // in this situation we want to delay the destruction until the flush occurs
        // so that any event listeners attached to the player are triggered.
        if (player.queued) {
          player.markedForDestroy = true;
        } else {
          player.destroy();
        }
      });
    }
  }

  void finishActiveQueriedAnimationOnElement(Object element) {
    final players = playersByQueriedElement[element];
    if (players != null) {
      _jsForEach(players, (TransitionAnimationPlayer player) => player.finish());
    }
  }

  Future<void> whenRenderingDone() {
    final completer = Completer<void>();
    if (players.isNotEmpty) {
      optimizeGroupPlayer(players).onDone(completer.complete);
    } else {
      completer.complete();
    }
    return completer.future;
  }

  void processLeaveNode(Object element) {
    final dom = _dom;
    final details = dom.getData(element, REMOVAL_FLAG) as ElementAnimationState?;
    if (details != null && jsTruthy(details.setForRemoval)) {
      // this will prevent it from removing it twice
      dom.setData(element, REMOVAL_FLAG, _nullRemovalState);
      if (details.namespaceId.isNotEmpty) {
        destroyInnerAnimations(element);
        final ns = _fetchNamespace(details.namespaceId);
        if (ns != null) {
          ns.clearElementCache(element);
        }
      }
      _onRemovalComplete(element, details.setForRemoval);
    }

    if (dom.hasClass(element, DISABLED_CLASSNAME)) {
      markElementAsDisabled(element, false);
    }

    for (final node in driver.query(element, DISABLED_SELECTOR, true)) {
      markElementAsDisabled(node, false);
    }
  }

  void flush([int microtaskId = -1]) {
    List<AnimationPlayer> players = const <AnimationPlayer>[];
    if (newHostElements.isNotEmpty) {
      newHostElements.forEach((element, ns) => _balanceNamespaceList(ns, element));
      newHostElements.clear();
    }

    if (totalAnimations != 0 && collectedEnterElements.isNotEmpty) {
      for (var i = 0; i < collectedEnterElements.length; i++) {
        final elm = collectedEnterElements[i];
        _dom.addClass(elm, STAR_CLASSNAME);
      }
    }

    if (_namespaceList.isNotEmpty && (totalQueuedPlayers != 0 || collectedLeaveElements.isNotEmpty)) {
      final cleanupFns = <void Function()>[];
      try {
        players = _flushAnimations(cleanupFns, microtaskId);
      } finally {
        for (var i = 0; i < cleanupFns.length; i++) {
          cleanupFns[i]();
        }
      }
    } else {
      for (var i = 0; i < collectedLeaveElements.length; i++) {
        final element = collectedLeaveElements[i];
        processLeaveNode(element);
      }
    }

    totalQueuedPlayers = 0;
    collectedEnterElements.clear();
    collectedLeaveElements.clear();
    // Callbacks registered while these run are dropped, as in Angular
    // (`forEach` does not visit appended items and the list is then reset).
    final flushFns = _flushFns;
    for (var i = 0, n = flushFns.length; i < n; i++) {
      flushFns[i]();
    }
    _flushFns = [];

    if (_whenQuietFns.isNotEmpty) {
      // we move these over to a variable so that
      // if any new callbacks are registered in another
      // flush they do not populate the existing set
      final quietFns = _whenQuietFns;
      _whenQuietFns = [];

      if (players.isNotEmpty) {
        optimizeGroupPlayer(players).onDone(() {
          for (final fn in quietFns) {
            fn();
          }
        });
      } else {
        for (final fn in quietFns) {
          fn();
        }
      }
    }
  }

  Never reportError(List<RuntimeError> errors) {
    throw triggerTransitionsFailed(errors);
  }

  List<TransitionAnimationPlayer> _flushAnimations(List<void Function()> cleanupFns, int microtaskId) {
    final dom = _dom;
    final driver = this.driver;
    final subTimelines = ElementInstructionMap();
    final skippedPlayers = <TransitionAnimationPlayer>[];
    final skippedPlayersMap = <Object, List<AnimationPlayer>>{};
    final queuedInstructions = <QueuedTransition>[];
    final queriedElements = <Object, List<TransitionAnimationPlayer>>{};
    final allPreStyleElements = <Object, Set<String>>{};
    final allPostStyleElements = <Object, Set<String>>{};

    final disabledElementsSet = <Object>{};
    for (final node in disabledNodes) {
      disabledElementsSet.add(node);
      final nodesThatAreDisabled = driver.query(node, QUEUED_SELECTOR, true);
      for (var i = 0; i < nodesThatAreDisabled.length; i++) {
        disabledElementsSet.add(nodesThatAreDisabled[i]);
      }
    }

    final bodyNode = this.bodyNode;
    final allTriggerElements = statesByElement.keys.toList();
    final enterNodeMap = _buildRootMap(dom, allTriggerElements, collectedEnterElements);

    // this must occur before the instructions are built below such that
    // the :enter queries match the elements (since the timeline queries
    // are fired during instruction building).
    final enterNodeMapIds = <Object, String>{};
    var i = 0;
    enterNodeMap.forEach((root, nodes) {
      final className = '$ENTER_CLASSNAME${i++}';
      enterNodeMapIds[root] = className;
      for (final node in nodes) {
        dom.addClass(node, className);
      }
    });

    final allLeaveNodes = <Object>[];
    final mergedLeaveNodes = <Object>{};
    final leaveNodesWithoutAnimations = <Object>{};
    for (var i = 0; i < collectedLeaveElements.length; i++) {
      final element = collectedLeaveElements[i];
      final details = dom.getData(element, REMOVAL_FLAG) as ElementAnimationState?;
      if (details != null && jsTruthy(details.setForRemoval)) {
        allLeaveNodes.add(element);
        mergedLeaveNodes.add(element);
        if (details.hasAnimation) {
          mergedLeaveNodes.addAll(driver.query(element, STAR_SELECTOR, true));
        } else {
          leaveNodesWithoutAnimations.add(element);
        }
      }
    }

    final leaveNodeMapIds = <Object, String>{};
    final leaveNodeMap = _buildRootMap(dom, allTriggerElements, mergedLeaveNodes.toList());
    leaveNodeMap.forEach((root, nodes) {
      final className = '$LEAVE_CLASSNAME${i++}';
      leaveNodeMapIds[root] = className;
      for (final node in nodes) {
        dom.addClass(node, className);
      }
    });

    cleanupFns.add(() {
      enterNodeMap.forEach((root, nodes) {
        final className = enterNodeMapIds[root]!;
        for (final node in nodes) {
          dom.removeClass(node, className);
        }
      });

      leaveNodeMap.forEach((root, nodes) {
        final className = leaveNodeMapIds[root]!;
        for (final node in nodes) {
          dom.removeClass(node, className);
        }
      });

      for (var i = 0; i < allLeaveNodes.length; i++) {
        processLeaveNode(allLeaveNodes[i]);
      }
    });

    final allPlayers = <TransitionAnimationPlayer>[];
    final erroneousTransitions = <AnimationTransitionInstruction>[];
    for (var i = _namespaceList.length - 1; i >= 0; i--) {
      final ns = _namespaceList[i];
      for (final entry in ns.drainQueuedTransitions(microtaskId)) {
        final player = entry.player;
        final element = entry.element;
        allPlayers.add(player);

        if (collectedEnterElements.isNotEmpty) {
          final details = dom.getData(element, REMOVAL_FLAG) as ElementAnimationState?;
          // animations for move operations (elements being removed and reinserted,
          // e.g. when the order of an *ngFor list changes) are currently not supported
          if (details != null && details.setForMove) {
            final previousTriggersValues = details.previousTriggersValues;
            if (previousTriggersValues != null && previousTriggersValues.containsKey(entry.triggerName)) {
              final previousValue = previousTriggersValues[entry.triggerName];

              // we need to restore the previous trigger value since the element has
              // only been moved and hasn't actually left the DOM
              final triggersWithStates = statesByElement[entry.element];
              if (triggersWithStates != null && triggersWithStates.containsKey(entry.triggerName)) {
                final state = triggersWithStates[entry.triggerName]!;
                state.value = previousValue;
                triggersWithStates[entry.triggerName] = state;
              }
            }

            player.destroy();
            continue;
          }
        }

        final nodeIsOrphaned = bodyNode == null || !driver.containsElement(bodyNode, element);
        // Every trigger element is a root of both maps (JavaScript would
        // concatenate `undefined` otherwise).
        final leaveClassName = leaveNodeMapIds[element] ?? 'undefined';
        final enterClassName = enterNodeMapIds[element] ?? 'undefined';
        final instruction = _buildInstruction(entry, subTimelines, enterClassName, leaveClassName, nodeIsOrphaned);
        final instructionErrors = instruction.errors;
        if (instructionErrors != null && instructionErrors.isNotEmpty) {
          erroneousTransitions.add(instruction);
          continue;
        }

        // even though the element may not be in the DOM, it may still
        // be added at a later point (due to the mechanics of content
        // projection and/or dynamic component insertion) therefore it's
        // important to still style the element.
        if (nodeIsOrphaned) {
          player.onStart(() => eraseStyles(dom, element, instruction.fromStyles));
          player.onDestroy(() => setStyles(dom, element, instruction.toStyles));
          skippedPlayers.add(player);
          continue;
        }

        // if an unmatched transition is queued and ready to go
        // then it SHOULD NOT render an animation and cancel the
        // previously running animations.
        if (entry.isFallbackTransition) {
          player.onStart(() => eraseStyles(dom, element, instruction.fromStyles));
          player.onDestroy(() => setStyles(dom, element, instruction.toStyles));
          skippedPlayers.add(player);
          continue;
        }

        // this means that if a parent animation uses this animation as a sub-trigger
        // then it will instruct the timeline builder not to add a player delay, but
        // instead stretch the first keyframe gap until the animation starts. This is
        // important in order to prevent extra initialization styles from being
        // required by the user for the animation.
        final timelines = <AnimationTimelineInstruction>[];
        for (final tl in instruction.timelines) {
          tl.stretchStartingKeyframe = true;
          if (!disabledNodes.contains(tl.element)) {
            timelines.add(tl);
          }
        }
        instruction.timelines = timelines;

        subTimelines.append(element, instruction.timelines);

        queuedInstructions.add(QueuedTransition(element, instruction, player));

        for (final element in instruction.queriedElements) {
          (queriedElements[element] ??= <TransitionAnimationPlayer>[]).add(player);
        }

        instruction.preStyleProps.forEach((element, stringMap) {
          if (stringMap.isNotEmpty) {
            final setVal = allPreStyleElements[element] ??= <String>{};
            setVal.addAll(stringMap);
          }
        });

        instruction.postStyleProps.forEach((element, stringMap) {
          final setVal = allPostStyleElements[element] ??= <String>{};
          setVal.addAll(stringMap);
        });
      }
    }

    if (erroneousTransitions.isNotEmpty) {
      final errors = <RuntimeError>[];
      for (final instruction in erroneousTransitions) {
        errors.add(transitionFailed(instruction.triggerName, instruction.errors!));
      }

      for (final player in allPlayers) {
        player.destroy();
      }
      reportError(errors);
    }

    final allPreviousPlayersMap = <Object, List<TransitionAnimationPlayer>>{};
    // this map tells us which element in the DOM tree is contained by
    // which animation. Further down this map will get populated once
    // the players are built and in doing so we can use it to efficiently
    // figure out if a sub player is skipped due to a parent player having priority.
    final animationElementMap = <Object, Object>{};
    for (final entry in queuedInstructions) {
      final element = entry.element;
      if (subTimelines.has(element)) {
        animationElementMap[element] = element;
        _beforeAnimationBuild(entry.player.namespaceId, entry.instruction, allPreviousPlayersMap);
      }
    }

    for (final player in skippedPlayers) {
      final element = player.element;
      final previousPlayers = _getPreviousPlayers(element, false, player.namespaceId, player.triggerName, null);
      _jsForEach(previousPlayers, (TransitionAnimationPlayer prevPlayer) {
        (allPreviousPlayersMap[element] ??= <TransitionAnimationPlayer>[]).add(prevPlayer);
        prevPlayer.destroy();
      });
    }

    // this is a special case for nodes that will be removed either by
    // having their own leave animations or by being queried in a container
    // that will be removed once a parent animation is complete. The idea
    // here is that * styles must be identical to ! styles because of
    // backwards compatibility (* is also filled in by default in many places).
    // Otherwise * styles will return an empty value or "auto" since the element
    // passed to getComputedStyle will not be visible (since * === destination)
    final replaceNodes = <Object>[
      for (final node in allLeaveNodes)
        if (_replacePostStylesAsPre(node, allPreStyleElements, allPostStyleElements)) node,
    ];

    // POST STAGE: fill the * styles
    final postStylesMap = <Object, StyleDataMap>{};
    final allLeaveQueriedNodes = _cloakAndComputeStyles(
      postStylesMap,
      driver,
      leaveNodesWithoutAnimations,
      allPostStyleElements,
      AUTO_STYLE,
    );

    for (final node in allLeaveQueriedNodes) {
      if (_replacePostStylesAsPre(node, allPreStyleElements, allPostStyleElements)) {
        replaceNodes.add(node);
      }
    }

    // PRE STAGE: fill the ! styles
    final preStylesMap = <Object, StyleDataMap>{};
    enterNodeMap.forEach((root, nodes) {
      _cloakAndComputeStyles(
        preStylesMap,
        driver,
        Set<Object>.of(nodes),
        allPreStyleElements,
        PRE_STYLE,
      );
    });

    for (final node in replaceNodes) {
      final post = postStylesMap[node];
      final pre = preStylesMap[node];
      postStylesMap[node] = <String, Object>{
        if (post != null) ...post,
        if (pre != null) ...pre,
      };
    }

    final rootPlayers = <TransitionAnimationPlayer>[];
    final subPlayers = <TransitionAnimationPlayer>[];
    final noParentAnimationElementDetected = Object();
    for (final entry in queuedInstructions) {
      final element = entry.element;
      final player = entry.player;
      final instruction = entry.instruction;
      // this means that it was never consumed by a parent animation which
      // means that it is independent and therefore should be set for animation
      if (subTimelines.has(element)) {
        if (disabledElementsSet.contains(element)) {
          player.onDestroy(() => setStyles(dom, element, instruction.toStyles));
          player.disabled = true;
          player.overrideTotalTime(instruction.totalTime);
          skippedPlayers.add(player);
          continue;
        }

        // this will flow up the DOM and query the map to figure out
        // if a parent animation has priority over it. In the situation
        // that a parent is detected then it will cancel the loop. If
        // nothing is detected, or it takes a few hops to find a parent,
        // then it will fill in the missing nodes and signal them as having
        // a detected parent (or a NO_PARENT value via a special constant).
        var parentWithAnimation = noParentAnimationElementDetected;
        if (animationElementMap.length > 1) {
          Object? elm = element;
          final parentsToAdd = <Object>[];
          while ((elm = dom.parentNode(elm!)) != null) {
            final detectedParent = animationElementMap[elm];
            if (detectedParent != null) {
              parentWithAnimation = detectedParent;
              break;
            }
            parentsToAdd.add(elm!);
          }
          for (final parent in parentsToAdd) {
            animationElementMap[parent] = parentWithAnimation;
          }
        }

        final innerPlayer = _buildAnimation(
          player.namespaceId,
          instruction,
          allPreviousPlayersMap,
          skippedPlayersMap,
          preStylesMap,
          postStylesMap,
        );

        player.setRealPlayer(innerPlayer);

        if (identical(parentWithAnimation, noParentAnimationElementDetected)) {
          rootPlayers.add(player);
        } else {
          final parentPlayers = playersByElement[parentWithAnimation];
          if (parentPlayers != null && parentPlayers.isNotEmpty) {
            player.parentPlayer = optimizeGroupPlayer(parentPlayers);
          }
          skippedPlayers.add(player);
        }
      } else {
        eraseStyles(dom, element, instruction.fromStyles);
        player.onDestroy(() => setStyles(dom, element, instruction.toStyles));
        // there still might be a ancestor player animating this
        // element therefore we will still add it as a sub player
        // even if its animation may be disabled
        subPlayers.add(player);
        if (disabledElementsSet.contains(element)) {
          skippedPlayers.add(player);
        }
      }
    }

    // find all of the sub players' corresponding inner animation players
    for (final player in subPlayers) {
      // even if no players are found for a sub animation it
      // will still complete itself after the next tick since it's Noop
      final playersForElement = skippedPlayersMap[player.element];
      if (playersForElement != null && playersForElement.isNotEmpty) {
        final innerPlayer = optimizeGroupPlayer(playersForElement);
        player.setRealPlayer(innerPlayer);
      }
    }

    // the reason why we don't actually play the animation is
    // because all that a skipped player is designed to do is to
    // fire the start/done transition callback events
    for (var i = 0, n = skippedPlayers.length; i < n; i++) {
      final player = skippedPlayers[i];
      final parentPlayer = player.parentPlayer;
      if (parentPlayer != null) {
        player.syncPlayerEvents(parentPlayer);
      } else {
        player.destroy();
      }
    }

    // run through all of the queued removals and see if they
    // were picked up by a query. If not then perform the removal
    // operation right away unless a parent animation is ongoing.
    for (var i = 0; i < allLeaveNodes.length; i++) {
      final element = allLeaveNodes[i];
      final details = dom.getData(element, REMOVAL_FLAG) as ElementAnimationState?;
      dom.removeClass(element, LEAVE_CLASSNAME);

      // this means the element has a removal animation that is being
      // taken care of and therefore the inner elements will hang around
      // until that animation is over (or the parent queried animation)
      if (details != null && details.hasAnimation) continue;

      final players = <TransitionAnimationPlayer>[];

      // if this element is queried or if it contains queried children
      // then we want for the element not to be removed from the page
      // until the queried animations have finished
      if (queriedElements.isNotEmpty) {
        final queriedPlayerResults = queriedElements[element];
        if (queriedPlayerResults != null && queriedPlayerResults.isNotEmpty) {
          players.addAll(queriedPlayerResults);
        }

        final queriedInnerElements = driver.query(element, NG_ANIMATING_SELECTOR, true);
        for (var j = 0; j < queriedInnerElements.length; j++) {
          final queriedPlayers = queriedElements[queriedInnerElements[j]];
          if (queriedPlayers != null && queriedPlayers.isNotEmpty) {
            players.addAll(queriedPlayers);
          }
        }
      }

      final activePlayers = <AnimationPlayer>[
        for (final p in players)
          if (!p.destroyed) p,
      ];
      if (activePlayers.isNotEmpty) {
        _removeNodesAfterAnimationDone(this, element, activePlayers);
      } else {
        processLeaveNode(element);
      }
    }

    // this is required so the cleanup method doesn't remove them
    allLeaveNodes.clear();

    for (final player in rootPlayers) {
      this.players.add(player);
      player.onDone(() {
        player.destroy();

        final index = this.players.indexOf(player);
        // Angular splices at the found index; `splice(-1, 1)` (never
        // expected here) would remove the last player.
        if (index >= 0) {
          this.players.removeAt(index);
        }
      });
      player.play();
    }

    return rootPlayers;
  }

  void afterFlush(void Function() callback) {
    _flushFns.add(callback);
  }

  void afterFlushAnimationsDone(void Function() callback) {
    _whenQuietFns.add(callback);
  }

  List<TransitionAnimationPlayer> _getPreviousPlayers(
    Object element,
    bool isQueriedElement, [
    String? namespaceId,
    String? triggerName,
    Object? toStateValue,
  ]) {
    var players = _emptyPlayerArray;
    if (isQueriedElement) {
      final queriedElementPlayers = playersByQueriedElement[element];
      if (queriedElementPlayers != null) {
        players = queriedElementPlayers;
      }
    } else {
      final elementPlayers = playersByElement[element];
      if (elementPlayers != null) {
        final isRemovalAnimation = !jsTruthy(toStateValue) || toStateValue == VOID_VALUE;
        players = <TransitionAnimationPlayer>[];
        for (final player in elementPlayers) {
          if (player.queued) continue;
          if (!isRemovalAnimation && player.triggerName != triggerName) continue;
          players.add(player);
        }
      }
    }
    final hasNamespaceId = namespaceId != null && namespaceId.isNotEmpty;
    final hasTriggerName = triggerName != null && triggerName.isNotEmpty;
    if (hasNamespaceId || hasTriggerName) {
      players = [
        for (final player in players)
          if ((!hasNamespaceId || namespaceId == player.namespaceId) &&
              (!hasTriggerName || triggerName == player.triggerName))
            player,
      ];
    }
    return players;
  }

  void _beforeAnimationBuild(
    String namespaceId,
    AnimationTransitionInstruction instruction,
    Map<Object, List<TransitionAnimationPlayer>> allPreviousPlayersMap,
  ) {
    final triggerName = instruction.triggerName;
    final rootElement = instruction.element;

    // when a removal animation occurs, ALL previous players are collected
    // and destroyed (even if they are outside of the current namespace)
    final targetNameSpaceId = instruction.isRemovalTransition ? null : namespaceId;
    final targetTriggerName = instruction.isRemovalTransition ? null : triggerName;

    for (final timelineInstruction in instruction.timelines) {
      final element = timelineInstruction.element;
      final isQueriedElement = !_dom.isSameNode(element, rootElement);
      final players = allPreviousPlayersMap[element] ??= <TransitionAnimationPlayer>[];
      final previousPlayers = _getPreviousPlayers(
        element,
        isQueriedElement,
        targetNameSpaceId,
        targetTriggerName,
        instruction.toState,
      );
      // `previousPlayers` may be the live `playersByQueriedElement` entry,
      // which the destroyed players remove themselves from.
      _jsForEach(previousPlayers, (TransitionAnimationPlayer player) {
        final realPlayer = player.getRealPlayer();
        final beforeDestroy = realPlayer.beforeDestroy;
        if (beforeDestroy != null) {
          beforeDestroy();
        }
        player.destroy();
        players.add(player);
      });
    }

    // this needs to be done so that the PRE/POST styles can be
    // computed properly without interfering with the previous animation
    eraseStyles(_dom, rootElement, instruction.fromStyles);
  }

  AnimationPlayer _buildAnimation(
    String namespaceId,
    AnimationTransitionInstruction instruction,
    Map<Object, List<TransitionAnimationPlayer>> allPreviousPlayersMap,
    Map<Object, List<AnimationPlayer>> skippedPlayersMap,
    Map<Object, StyleDataMap> preStylesMap,
    Map<Object, StyleDataMap> postStylesMap,
  ) {
    final dom = _dom;
    final triggerName = instruction.triggerName;
    final rootElement = instruction.element;

    // we first run this so that the previous animation player
    // data can be passed into the successive animation players
    final allQueriedPlayers = <TransitionAnimationPlayer>[];
    final allConsumedElements = <Object>{};
    final allSubElements = <Object>{};
    final allNewPlayers = <AnimationPlayer>[];
    for (final timelineInstruction in instruction.timelines) {
      final element = timelineInstruction.element;
      allConsumedElements.add(element);

      // FIXME (matsko): make sure to-be-removed animations are removed properly
      final details = dom.getData(element, REMOVAL_FLAG) as ElementAnimationState?;
      if (details != null && details.removedBeforeQueried) {
        allNewPlayers.add(NoopAnimationPlayer(timelineInstruction.duration, timelineInstruction.delay));
        continue;
      }
      final isQueriedElement = !dom.isSameNode(element, rootElement);
      final previousPlayers = <AnimationPlayer>[];
      for (final p in allPreviousPlayersMap[element] ?? _emptyPlayerArray) {
        _flattenGroupPlayersRecur(p.getRealPlayer(), previousPlayers);
      }
      // the `element` is not apart of the AnimationPlayer definition, but
      // Mock/WebAnimations
      // use the element within their implementation. This will be added in Angular5 to
      // AnimationPlayer
      previousPlayers.removeWhere((p) {
        final pe = p.element;
        return pe == null || !dom.isSameNode(pe, element);
      });

      final preStyles = preStylesMap[element];
      final postStyles = postStylesMap[element];

      final keyframes = normalizeKeyframes(
        _normalizer,
        timelineInstruction.keyframes,
        preStyles,
        postStyles,
      );
      final player = _buildPlayer(timelineInstruction, keyframes, previousPlayers);

      // this means that this particular player belongs to a sub trigger. It is
      // important that we match this player up with the corresponding (@trigger.listener)
      if (timelineInstruction.subTimeline) {
        allSubElements.add(element);
      }

      if (isQueriedElement) {
        final wrappedPlayer = TransitionAnimationPlayer(namespaceId, triggerName, element);
        wrappedPlayer.setRealPlayer(player);
        allQueriedPlayers.add(wrappedPlayer);
      }

      allNewPlayers.add(player);
    }

    for (final player in allQueriedPlayers) {
      (playersByQueriedElement[player.element] ??= <TransitionAnimationPlayer>[]).add(player);
      player.onDone(() => _deleteOrUnsetInMap(playersByQueriedElement, player.element, player));
    }

    for (final element in allConsumedElements) {
      dom.addClass(element, NG_ANIMATING_CLASSNAME);
    }
    final player = optimizeGroupPlayer(allNewPlayers);
    player.onDestroy(() {
      for (final element in allConsumedElements) {
        dom.removeClass(element, NG_ANIMATING_CLASSNAME);
      }
      setStyles(dom, rootElement, instruction.toStyles);
    });

    // this basically makes all of the callbacks for sub element animations
    // be dependent on the upper players for when they finish
    for (final element in allSubElements) {
      (skippedPlayersMap[element] ??= <AnimationPlayer>[]).add(player);
    }

    return player;
  }

  AnimationPlayer _buildPlayer(
    AnimationTimelineInstruction instruction,
    List<StyleDataMap> keyframes,
    List<AnimationPlayer> previousPlayers,
  ) {
    if (keyframes.isNotEmpty) {
      return driver.animate(
        instruction.element,
        keyframes,
        instruction.duration,
        instruction.delay,
        instruction.easing,
        previousPlayers,
      );
    }

    // special case for when an empty transition|definition is provided
    // ... there is no point in rendering an empty animation
    return NoopAnimationPlayer(instruction.duration, instruction.delay);
  }
}

/// The player of a trigger transition: queued until the flush builds the
/// real (driver) player, which it then wraps.
class TransitionAnimationPlayer extends AnimationPlayer {
  TransitionAnimationPlayer(this.namespaceId, this.triggerName, this.element);

  AnimationPlayer _player = NoopAnimationPlayer();
  bool _containsRealPlayer = false;

  final Map<String, List<void Function()>> _queuedCallbacks = {};
  bool _destroyed = false;

  bool get destroyed => _destroyed;

  @override
  AnimationPlayer? parentPlayer;

  bool markedForDestroy = false;

  bool _queued = true;

  bool get queued => _queued;

  num _totalTime = 0;

  @override
  num get totalTime => _totalTime;

  String namespaceId;
  String triggerName;

  @override
  Object element;

  void setRealPlayer(AnimationPlayer player) {
    if (_containsRealPlayer) return;

    _player = player;
    // Angular: `listenOnPlayer(player, phase, undefined, callback)`.
    _queuedCallbacks.forEach((phase, callbacks) {
      for (final callback in callbacks) {
        switch (phase) {
          case 'start':
            player.onStart(callback);
          case 'done':
            player.onDone(callback);
          case 'destroy':
            player.onDestroy(callback);
        }
      }
    });

    _queuedCallbacks.clear();
    _containsRealPlayer = true;
    overrideTotalTime(player.totalTime);
    _queued = false;
  }

  AnimationPlayer getRealPlayer() => _player;

  void overrideTotalTime(num totalTime) {
    _totalTime = totalTime;
  }

  void syncPlayerEvents(AnimationPlayer player) {
    final p = _player;
    player.onStart(() => p.triggerCallback('start'));
    player.onDone(finish);
    player.onDestroy(destroy);
  }

  void _queueEvent(String name, void Function() callback) {
    (_queuedCallbacks[name] ??= <void Function()>[]).add(callback);
  }

  @override
  void onDone(void Function() fn) {
    if (_queued) {
      _queueEvent('done', fn);
    }
    _player.onDone(fn);
  }

  @override
  void onStart(void Function() fn) {
    if (_queued) {
      _queueEvent('start', fn);
    }
    _player.onStart(fn);
  }

  @override
  void onDestroy(void Function() fn) {
    if (_queued) {
      _queueEvent('destroy', fn);
    }
    _player.onDestroy(fn);
  }

  @override
  void init() {
    _player.init();
  }

  @override
  bool hasStarted() => _queued ? false : _player.hasStarted();

  @override
  void play() {
    if (!_queued) _player.play();
  }

  @override
  void pause() {
    if (!_queued) _player.pause();
  }

  @override
  void restart() {
    if (!_queued) _player.restart();
  }

  @override
  void finish() {
    _player.finish();
  }

  @override
  void destroy() {
    _destroyed = true;
    _player.destroy();
  }

  @override
  void reset() {
    if (!_queued) _player.reset();
  }

  @override
  void setPosition(num p) {
    if (!_queued) {
      _player.setPosition(p);
    }
  }

  @override
  num getPosition() => _queued ? 0 : _player.getPosition();

  /// Internal.
  @override
  void triggerCallback(String phaseName) {
    _player.triggerCallback(phaseName);
  }
}

List<V>? _deleteOrUnsetInMap<T, V>(Map<T, List<V>> map, T key, V value) {
  final currentValues = map[key];
  if (currentValues != null) {
    if (currentValues.isNotEmpty) {
      final index = currentValues.indexOf(value);
      // Angular splices at the found index; `splice(-1, 1)` (never expected
      // here) would remove the last value.
      if (index >= 0) {
        currentValues.removeAt(index);
      }
    }
    if (currentValues.isEmpty) {
      map.remove(key);
    }
  }
  return currentValues;
}

/// Angular's `normalizeTriggerValue`: the value as it is (`null` for
/// `undefined`).
Object? normalizeTriggerValue(Object? value) {
  // we use `!= null` here because it's the most simple
  // way to test against a "falsy" value without mixing
  // in empty strings or a zero value. DO NOT OPTIMIZE.
  return value != null ? value : null;
}

bool _isTriggerEventValid(String eventName) => eventName == 'start' || eventName == 'done';

String _cloakElement(AnimationDom dom, Object element, [String? value]) {
  final oldValue = dom.getStyle(element, 'display');
  dom.setStyle(element, 'display', value ?? 'none');
  return oldValue;
}

List<Object> _cloakAndComputeStyles(
  Map<Object, StyleDataMap> valuesMap,
  AnimationDriver driver,
  Set<Object> elements,
  Map<Object, Set<String>> elementPropsMap,
  String defaultStyle,
) {
  final dom = driver.dom;
  final cloakVals = <String>[];
  for (final element in elements) {
    cloakVals.add(_cloakElement(dom, element));
  }

  final failedElements = <Object>[];

  elementPropsMap.forEach((element, props) {
    final styles = <String, Object>{};
    for (final prop in props) {
      final value = driver.computeStyle(element, prop, defaultStyle);
      styles[prop] = value;

      // there is no easy way to detect this because a sub element could be removed
      // by a parent animation element being detached.
      if (value.isEmpty) {
        dom.setData(element, REMOVAL_FLAG, _nullRemovedQueriedState);
        failedElements.add(element);
      }
    }
    valuesMap[element] = styles;
  });

  // we use a index variable here since Set.forEach(a, i) does not return
  // an index value for the closure (but instead just the value)
  var i = 0;
  for (final element in elements) {
    _cloakElement(dom, element, cloakVals[i++]);
  }

  return failedElements;
}

/*
Since the Angular renderer code will return a collection of inserted
nodes in all areas of a DOM tree, it's up to this algorithm to figure
out which nodes are roots for each animation @trigger.

By placing each inserted node into a Set and traversing upwards, it
is possible to find the @trigger elements and well any direct *star
insertion nodes, if a @trigger root is found then the enter element
is placed into the Map[@trigger] spot.
 */
Map<Object, List<Object>> _buildRootMap(AnimationDom dom, List<Object> roots, List<Object> nodes) {
  final rootMap = <Object, List<Object>>{};
  for (final root in roots) {
    rootMap[root] = <Object>[];
  }

  if (nodes.isEmpty) return rootMap;

  final nullNode = _nullNode;
  final nodeSet = Set<Object>.of(nodes);
  final localRootMap = <Object, Object>{};

  Object getRoot(Object? node) {
    if (node == null) return nullNode;

    var root = localRootMap[node];
    if (root != null) return root;

    final parent = dom.parentNode(node);
    if (rootMap.containsKey(parent)) {
      // ngIf inside @trigger
      root = parent!;
    } else if (nodeSet.contains(parent)) {
      // ngIf inside ngIf
      root = nullNode;
    } else {
      // recurse upwards
      root = getRoot(parent);
    }

    localRootMap[node] = root;
    return root;
  }

  for (final node in nodes) {
    final root = getRoot(node);
    if (!identical(root, nullNode)) {
      rootMap[root]!.add(node);
    }
  }

  return rootMap;
}

final Object _nullNode = Object();

void _removeNodesAfterAnimationDone(
    TransitionAnimationEngine engine, Object element, List<AnimationPlayer> players) {
  optimizeGroupPlayer(players).onDone(() => engine.processLeaveNode(element));
}

void _flattenGroupPlayersRecur(AnimationPlayer player, List<AnimationPlayer> finalPlayers) {
  if (player is AnimationGroupPlayer) {
    final players = player.players;
    for (var i = 0; i < players.length; i++) {
      _flattenGroupPlayersRecur(players[i], finalPlayers);
    }
  } else {
    finalPlayers.add(player);
  }
}

bool _objEquals(Map<String, Object?> a, Map<String, Object?> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    final prop = entry.key;
    if (!b.containsKey(prop) || !jsStrictEquals(entry.value, b[prop])) return false;
  }
  return true;
}

bool _replacePostStylesAsPre(
  Object element,
  Map<Object, Set<String>> allPreStyleElements,
  Map<Object, Set<String>> allPostStyleElements,
) {
  final postEntry = allPostStyleElements[element];
  if (postEntry == null) return false;

  final preEntry = allPreStyleElements[element];
  if (preEntry != null) {
    preEntry.addAll(postEntry);
  } else {
    allPreStyleElements[element] = postEntry;
  }

  allPostStyleElements.remove(element);
  return true;
}

/// `Array.prototype.forEach`: visits the indexes below the initial length
/// that still exist, so that [fn] may remove items of [list] (the following
/// items are then skipped, as in JavaScript).
void _jsForEach<T>(List<T> list, void Function(T item) fn) {
  for (var i = 0, n = list.length; i < n && i < list.length; i++) {
    fn(list[i]);
  }
}

/// `Array.prototype.sort` as implemented by V8 (TimSort) for arrays of fewer
/// than 64 items: the leading run is detected (and reversed when strictly
/// descending), then the rest is binary-insertion sorted. The queued
/// transitions comparator is not a consistent order (two unrelated elements
/// compare as `-1` both ways), so the algorithm matters for the result.
///
/// Longer arrays are sorted the same way (V8 would merge runs of at least
/// 32 items; the result is the same for consistent comparators).
void _jsSort<T>(List<T> list, int Function(T a, T b) compare) {
  final length = list.length;
  if (length < 2) return;

  // CountAndMakeRun(0, length)
  var runLength = 2;
  final isDescending = compare(list[1], list[0]) < 0;
  var previousElement = list[1];
  for (var idx = 2; idx < length; idx++) {
    final currentElement = list[idx];
    final order = compare(currentElement, previousElement);
    if (isDescending ? order >= 0 : order < 0) break;
    previousElement = currentElement;
    runLength++;
  }
  if (isDescending) {
    for (var lo = 0, hi = runLength - 1; lo < hi; lo++, hi--) {
      final tmp = list[lo];
      list[lo] = list[hi];
      list[hi] = tmp;
    }
  }

  // BinaryInsertionSort(0, runLength, length)
  for (var start = runLength; start < length; start++) {
    var left = 0;
    var right = start;
    final pivot = list[start];
    // Invariants: pivot >= all in [0, left); pivot < all in [right, start).
    while (left < right) {
      final mid = left + ((right - left) >> 1);
      if (compare(pivot, list[mid]) < 0) {
        right = mid;
      } else {
        left = mid + 1;
      }
    }
    for (var p = start; p > left; p--) {
      list[p] = list[p - 1];
    }
    list[left] = pivot;
  }
}

void _noop() {}

void _noopRemovalComplete(Object element, Object? context) {}
