// Port of ng-devtools-backend/src/lib/config/config.ts.
import '../protocol/messages.dart' show DevtoolsConfigKeys;

/// Backend feature switches set by the UI (`setConfig`).
class DevtoolsConfigState {
  final Map<String, bool> _config = {for (final k in DevtoolsConfigKeys.all) k: false};
  final Map<String, List<void Function(bool)>> _listeners = {};

  Map<String, bool> snapshot() => Map.of(_config);

  bool operator [](String key) => _config[key] ?? false;

  void set(Map<String, Object?> cfg) {
    final previous = Map.of(_config);
    cfg.forEach((k, v) {
      if (v is bool) _config[k] = v;
    });
    for (final k in cfg.keys) {
      if (cfg[k] is bool && cfg[k] != previous[k]) {
        for (final cb in List.of(_listeners[k] ?? const <void Function(bool)>[])) {
          cb(cfg[k]! as bool);
        }
      }
    }
  }

  void Function() onChange(String key, void Function(bool value) cb) {
    final list = _listeners.putIfAbsent(key, () => []);
    list.add(cb);
    return () => list.remove(cb);
  }

  void Function() onValue(String key, void Function(bool value) cb) {
    final off = onChange(key, cb);
    cb(this[key]);
    return off;
  }
}

DevtoolsConfigState? _instance;

DevtoolsConfigState getConfig() => _instance ??= DevtoolsConfigState();
