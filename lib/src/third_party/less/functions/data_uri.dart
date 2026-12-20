// Port of less.js `lib/less/functions/data-uri.js`. Apache License 2.0, see LICENSE.

import 'dart:convert';

import '../data/mime_types.dart';
import '../environment/file_manager.dart';
import '../js.dart';
import '../less_error.dart';
import '../tree/node.dart';
import '../tree/quoted.dart';
import '../tree/url.dart';
import 'function_caller.dart';
import 'function_registry.dart';

/// The file that the argument of a function is the path of: its path, without
/// the fragment (which is apart), and its contents, null when it does not exist.
({String path, String fragment, LoadedBytes? file, LessError? error}) loadArgument(FunctionCaller call, Node node) {
  final value = node.value;
  if (value is! String) jsTypeError('filePath.indexOf is not a function');
  final fragmentStart = value.indexOf('#');
  final path = fragmentStart == -1 ? value : value.substring(0, fragmentStart);
  final fragment = fragmentStart == -1 ? '' : value.substring(fragmentStart);

  final info = call.fileInfo;
  final currentDirectory = info.rewriteUrls != 0 ? info.currentDirectory : info.entryPath;
  final manager = call.context.fileManager;
  if (manager == null) {
    final error = LessError(type: 'File', message: 'Can not set up FileManager for $path');
    return (path: path, fragment: fragment, file: null, error: error);
  }
  try {
    return (path: path, fragment: fragment, file: manager.loadBytes(path, currentDirectory), error: null);
  } on LessError catch (e) {
    return (path: path, fragment: fragment, file: null, error: e);
  }
}

Object? dataUri(FunctionCaller call, Args args) {
  final mimetypeNode = args[1] == null ? null : args[0];
  final filePathNode = args[1] ?? args.require(0);

  final (:path, :fragment, :file, error: _) = loadArgument(call, filePathNode);
  if (file == null) {
    call.context.logger?.warn('Skipped data-uri embedding of $path because file not found');
    return Url(filePathNode, index: call.index, fileInfo: call.fileInfo).eval(call.context);
  }

  String mimetype;
  final bool useBase64;
  // detect the mimetype if not given
  if (mimetypeNode == null) {
    mimetype = lookupMimeType(path);
    // use base 64 unless it's an ASCII or UTF-8 format
    useBase64 = mimetype != 'image/svg+xml' && !isTextMimeType(mimetype);
    if (useBase64) mimetype += ';base64';
  } else {
    mimetype = jsString(mimetypeNode.value);
    useBase64 = mimetype.endsWith(';base64');
  }

  final contents =
      useBase64 ? base64.encode(file.contents) : Uri.encodeComponent(utf8.decode(file.contents, allowMalformed: true));
  return Url(
      Quoted('"', 'data:$mimetype,$contents$fragment', escaped: false, index: call.index, fileInfo: call.fileInfo),
      index: call.index,
      fileInfo: call.fileInfo);
}
