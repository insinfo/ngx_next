// Port of less.js `lib/less/tree/url.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'node.dart';
import 'quoted.dart';

final RegExp _special = RegExp(r'''[()'"\s]''');
final RegExp _data = RegExp(r'^\s*data:');

/// `url(...)`
class Url extends Node {
  Url(Node value, {int? index, FileInfo? fileInfo, this.isEvald = false}) {
    this.value = value;
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.url;

  final bool isEvald;

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('url(');
    (value as Node).genCSS(context, output);
    output.add(')');
  }

  @override
  Node eval(Context context) {
    final result = (value as Node).eval(context);
    if (!isEvald) {
      // Add the rootpath if the URL requires a rewrite
      var rootpath = fileInfo.rootpath;
      final text = result.value;
      String path;
      if (rootpath != null && text is String && context.pathRequiresRewrite(text)) {
        if (result is! Quoted || result.quote.isEmpty) {
          rootpath = rootpath.replaceAllMapped(_special, (m) => '\\${m[0]}');
        }
        path = context.rewritePath(text, rootpath);
      } else {
        path = context.normalizePathOf(text);
      }

      // Add url args if enabled
      if (context.urlArgs.isNotEmpty && !_data.hasMatch(path)) {
        final urlArgs = '${path.contains('?') ? '&' : '?'}${context.urlArgs}';
        path = path.contains('#') ? path.replaceFirst('#', '$urlArgs#') : path + urlArgs;
      }
      result.value = path;
    }
    return Url(result, index: index, fileInfo: fileInfo, isEvald: true);
  }
}
