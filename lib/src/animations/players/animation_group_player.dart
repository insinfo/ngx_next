// Port of angular/packages/animations/src/players/animation_group_player.ts
// (Angular's `ɵAnimationGroupPlayer`).
import 'dart:async';
import 'dart:math' as math;

import 'animation_player.dart';

/// A programmatic controller for a group of reusable animations. Used
/// internally to control animations.
class AnimationGroupPlayer extends AnimationPlayer {
  AnimationGroupPlayer(List<AnimationPlayer> players) : players = players {
    var doneCount = 0;
    var destroyCount = 0;
    var startCount = 0;
    final total = players.length;

    if (total == 0) {
      scheduleMicrotask(_onFinish);
    } else {
      for (final player in players) {
        player.onDone(() {
          if (++doneCount == total) {
            _onFinish();
          }
        });
        player.onDestroy(() {
          if (++destroyCount == total) {
            _onDestroy();
          }
        });
        player.onStart(() {
          if (++startCount == total) {
            _onStart();
          }
        });
      }
    }

    num time = 0;
    for (final player in players) {
      time = math.max(time, player.totalTime);
    }
    totalTime = time;
  }

  List<void Function()> _onDoneFns = [];
  List<void Function()> _onStartFns = [];
  bool _finished = false;
  bool _started = false;
  bool _destroyed = false;
  List<void Function()> _onDestroyFns = [];

  @override
  AnimationPlayer? parentPlayer;

  @override
  num totalTime = 0;

  final List<AnimationPlayer> players;

  void _onFinish() {
    if (!_finished) {
      _finished = true;
      final fns = _onDoneFns;
      for (var i = 0, n = fns.length; i < n; i++) {
        fns[i]();
      }
      _onDoneFns = [];
    }
  }

  @override
  void init() {
    for (final player in players) {
      player.init();
    }
  }

  @override
  void onStart(void Function() fn) {
    _onStartFns.add(fn);
  }

  void _onStart() {
    if (!hasStarted()) {
      _started = true;
      final fns = _onStartFns;
      for (var i = 0, n = fns.length; i < n; i++) {
        fns[i]();
      }
      _onStartFns = [];
    }
  }

  @override
  void onDone(void Function() fn) {
    _onDoneFns.add(fn);
  }

  @override
  void onDestroy(void Function() fn) {
    _onDestroyFns.add(fn);
  }

  @override
  bool hasStarted() => _started;

  @override
  void play() {
    if (parentPlayer == null) {
      init();
    }
    _onStart();
    for (final player in players) {
      player.play();
    }
  }

  @override
  void pause() {
    for (final player in players) {
      player.pause();
    }
  }

  @override
  void restart() {
    for (final player in players) {
      player.restart();
    }
  }

  @override
  void finish() {
    _onFinish();
    for (final player in players) {
      player.finish();
    }
  }

  @override
  void destroy() {
    _onDestroy();
  }

  void _onDestroy() {
    if (!_destroyed) {
      _destroyed = true;
      _onFinish();
      for (final player in players) {
        player.destroy();
      }
      final fns = _onDestroyFns;
      for (var i = 0, n = fns.length; i < n; i++) {
        fns[i]();
      }
      _onDestroyFns = [];
    }
  }

  @override
  void reset() {
    for (final player in players) {
      player.reset();
    }
    _destroyed = false;
    _finished = false;
    _started = false;
  }

  @override
  void setPosition(num p) {
    final timeAtPosition = p * totalTime;
    for (final player in players) {
      final playerTotal = player.totalTime;
      final position = playerTotal != 0 && !playerTotal.isNaN ? math.min<num>(1, timeAtPosition / playerTotal) : 1;
      player.setPosition(position);
    }
  }

  @override
  num getPosition() {
    AnimationPlayer? longestPlayer;
    for (final player in players) {
      if (longestPlayer == null || player.totalTime > longestPlayer.totalTime) {
        longestPlayer = player;
      }
    }
    return longestPlayer != null ? longestPlayer.getPosition() : 0;
  }

  @override
  void Function()? get beforeDestroy => _beforeDestroy;

  void _beforeDestroy() {
    for (final player in players) {
      final fn = player.beforeDestroy;
      if (fn != null) {
        fn();
      }
    }
  }

  @override
  void triggerCallback(String phaseName) {
    final methods = phaseName == 'start' ? _onStartFns : _onDoneFns;
    for (var i = 0, n = methods.length; i < n; i++) {
      methods[i]();
    }
    methods.length = 0;
  }
}
