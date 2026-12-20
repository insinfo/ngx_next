// Port of less.js `lib/less/tree/comment.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'debug_info.dart';
import 'node.dart';

class Comment extends Node {
  Comment(String value, {this.isLineComment = false, int? index, FileInfo? fileInfo}) {
    this.value = value;
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.comment;

  final bool isLineComment;
  DebugInfo? debugInfo;

  @override
  bool get allowRoot => true;

  @override
  void genCSS(Context context, CssOutput output) {
    if (debugInfo != null) output.add(getDebugInfo(context, debugInfo), fileInfo, index);
    output.add(value as String);
  }

  bool isSilent(Context context) {
    if (isLineComment) return true;
    final text = value as String;
    return context.compress && (text.length < 3 || text.codeUnitAt(2) != 0x21);
  }
}
