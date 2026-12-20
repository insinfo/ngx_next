// Port of less.js `lib/less-node/image-size.js`. Apache License 2.0, see LICENSE.

import '../data/image_size.dart';
import '../less_error.dart';
import '../tree/dimension.dart';
import '../tree/expression.dart';
import 'data_uri.dart';
import 'function_caller.dart';
import 'function_registry.dart';

ImageSize _size(FunctionCaller call, Args args) {
  final (:path, fragment: _, :file, :error) = loadArgument(call, args.require(0));
  if (file == null) throw error!;
  return readImageSize(file.contents) ??
      (throw LessError(type: 'File', message: "Unrecognised image format for '$path'"));
}

final Map<String, LessFunction> imageFunctions = {
  'image-size': (call, args) {
    final size = _size(call, args);
    return Expression([Dimension.withUnit(size.width, 'px'), Dimension.withUnit(size.height, 'px')]);
  },
  'image-width': (call, args) => Dimension.withUnit(_size(call, args).width, 'px'),
  'image-height': (call, args) => Dimension.withUnit(_size(call, args).height, 'px'),
};
