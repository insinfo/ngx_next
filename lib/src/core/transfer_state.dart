// Port of angular/packages/core/src/transfer_state.ts.
import 'dart:convert';

import 'render/dom_adapter.dart';

/// A typed key into [TransferState].
class StateKey<T> {
  const StateKey(this.key);
  final String key;
  @override
  bool operator ==(Object other) => other is StateKey && other.key == key;
  @override
  int get hashCode => key.hashCode;
  @override
  String toString() => key;
}

StateKey<T> makeStateKey<T>(String key) => StateKey<T>(key);

/// A key-value store transferred from the server to the client application,
/// serialized as JSON into `<script id="{appId}-state" type="application/json">`.
class TransferState {
  TransferState();

  /// Restores state written by the server (no-op on the server).
  factory TransferState.fromDocument(DomAdapter dom, String appId) {
    final ts = TransferState();
    final script = dom.getElementById('$appId-state');
    if (script != null && dom.nodeName(script).toUpperCase() == 'SCRIPT') {
      final text = dom.textContent(script);
      if (text != null && text.isNotEmpty) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map<String, Object?>) ts.store.addAll(decoded);
        } catch (e) {
          // ignore: avoid_print
          print('Exception while restoring TransferState for app $appId: $e');
        }
      }
    }
    return ts;
  }

  final Map<String, Object?> store = {};
  final Map<String, Object? Function()> _onSerializeCallbacks = {};

  /// Values are JSON-decoded (maps, lists, num, String, bool, null); use a
  /// `fromJson` on the result for typed models.
  T get<T>(StateKey<T> key, T defaultValue) {
    if (!store.containsKey(key.key)) return defaultValue;
    final value = store[key.key];
    return value != null ? value as T : defaultValue;
  }

  void set<T>(StateKey<T> key, T value) => store[key.key] = value;

  void remove<T>(StateKey<T> key) => store.remove(key.key);

  bool hasKey<T>(StateKey<T> key) => store.containsKey(key.key);

  bool get isEmpty => store.isEmpty;

  void onSerialize<T>(StateKey<T> key, T Function() callback) => _onSerializeCallbacks[key.key] = callback;

  String toJson() {
    _onSerializeCallbacks.forEach((key, cb) {
      try {
        store[key] = cb();
      } catch (e) {
        // ignore: avoid_print
        print('Exception in onSerialize callback: $e');
      }
    });
    return jsonEncode(store).replaceAll('<', r'\u003C').replaceAll('/', r'\u002F');
  }
}
