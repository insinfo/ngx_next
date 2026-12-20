// Values of JavaScript in Dart, the same with every compiler.
import 'dart:js_interop';
import 'dart:typed_data' show TypedData;

const bool _isWasm = bool.fromEnvironment('dart.tool.dart2wasm');

/// The Dart value of the JSON-like [value].
///
/// JavaScript has a single type of numbers, which dart2wasm converts to
/// `double`: the integers among them are given as `int`, the type they have in
/// programs compiled to JavaScript (where they are `double`s too).
Object? dartOf(JSAny? value) {
  final converted = value.dartify();
  return _isWasm ? _withIntegers(converted) : converted;
}

/// [value] with its integral numbers as `int`. Its lists and maps are new
/// ones, which `dartify` created.
Object? _withIntegers(Object? value) {
  switch (value) {
    case double():
      // The largest integers of JavaScript numbers.
      return value.abs() <= 9007199254740991 && value == value.truncateToDouble() && !(value == 0 && value.isNegative)
          ? value.toInt()
          : value;
    case TypedData():
      return value;
    case List<Object?>():
      for (var i = 0; i < value.length; i++) {
        value[i] = _withIntegers(value[i]);
      }
    case Map<Object?, Object?>():
      value.updateAll((_, v) => _withIntegers(v));
  }
  return value;
}
