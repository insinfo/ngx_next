// Port of less.js `lib/less/functions/string.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/node.dart';
import '../tree/quoted.dart';
import 'function_caller.dart';
import 'function_registry.dart';

String _text(Args args, int i, String method) {
  final value = args.require(i).value;
  if (value == null) jsUndefined(method);
  return value is String ? value : jsTypeError('result.$method is not a function');
}

Object? _escape(FunctionCaller call, Args args) {
  final value = Uri.encodeFull(jsString(args.require(0).value))
      .replaceAll('=', '%3D')
      .replaceAll(':', '%3A')
      .replaceAll('#', '%23')
      .replaceAll(';', '%3B')
      .replaceAll('(', '%28')
      .replaceAll(')', '%29');
  // Percent escapes are literal CSS, not Less source.
  return Anonymous(value)..preventReparse = value.contains('%');
}

Object? _replace(FunctionCaller call, Args args) {
  final string = args.require(0);
  final replacement = args.require(2, 'type');
  final flags = args[3] == null ? '' : jsString(args[3]!.value);
  for (final flag in flags.split('')) {
    if (!'dgimsu'.contains(flag) || flags.indexOf(flag) != flags.lastIndexOf(flag)) {
      throw LessError(message: "Invalid flags supplied to RegExp constructor '$flags'");
    }
  }
  final pattern = jsString(args.require(1).value);
  final RegExp regExp;
  try {
    regExp = RegExp(pattern,
        caseSensitive: !flags.contains('i'),
        multiLine: flags.contains('m'),
        dotAll: flags.contains('s'),
        unicode: flags.contains('u'));
  } on FormatException catch (e) {
    throw LessError(message: 'Invalid regular expression: /$pattern/: ${e.message}');
  }
  final text = _text(args, 0, 'replace');
  final result = jsReplace(text, regExp, replacement is Quoted ? replacement.text : replacement.toCSS(Context()),
      global: flags.contains('g'));
  return _quotedLike(string, result);
}

Quoted _quotedLike(Node string, String text) =>
    string is Quoted ? Quoted(string.quote, text, escaped: string.escaped) : Quoted('', text);

final RegExp _placeholder = RegExp('%[sda]', caseSensitive: false);

Object? _format(FunctionCaller call, Args args) {
  var result = _text(args, 0, 'replace');
  for (final arg in args.list.skip(1)) {
    result = result.replaceFirstMapped(_placeholder, (m) {
      final kind = m[0]!.codeUnitAt(1);
      final isString = kind == 0x73 || kind == 0x53; // s S
      final value = arg is Quoted && isString ? arg.text : arg.toCSS(Context());
      return kind < 0x61 ? Uri.encodeComponent(value) : value;
    });
  }
  return _quotedLike(args[0]!, result.replaceAll('%%', '%'));
}

final Map<String, LessFunction> stringFunctions = {
  'e': (call, args) {
    final value = args.require(0).value;
    return Quoted('"', value == null || value == 0.0 ? '' : jsString(value));
  },
  'escape': _escape,
  'replace': _replace,
  '%': _format,
};
