// Ported from angular/packages/compiler/src/i18n/i18n_ast.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * TS `I18nMeta = Message | Node` is the marker interface [I18nMeta], implemented by [Message]
//   and [Node]. The `i18n` fields of the ml_parser / render3 ASTs hold an `I18nMeta?`.
// * TS object literals keyed by placeholder name / ICU case are insertion-ordered Dart `Map`s.
//   Wherever upstream iterates them with `Object.keys` (which lists array-index-like keys first,
//   in ascending numeric order) the port goes through [jsObjectKeys] so that serialized output and
//   message ids stay bit-exact with Angular even for ICU cases such as `{x, select, 1 {..} 0 {..}}`.
// * Visitors return `Object?`; the TS `context?: any` parameter is an optional positional
//   `Object?` argument.

import '../parse_util.dart';
import 'js_compat.dart';

/// Each HTML node that is affected by an i18n tag also has an `i18n` property of type [I18nMeta].
///
/// This information is either a [Message], which indicates it is the root of an i18n message, or a
/// [Node], which indicates it is part of a containing [Message].
abstract interface class I18nMeta {}

/// Describes the text contents of a placeholder as it appears in an ICU expression, including its
/// source span information.
class MessagePlaceholder {
  MessagePlaceholder(this.text, this.sourceSpan);

  /// The text contents of the placeholder
  final String text;

  /// The source span of the placeholder
  final ParseSourceSpan sourceSpan;
}

class Message implements I18nMeta {
  /// [nodes] message AST
  /// [placeholders] maps placeholder names to static content and their source spans
  /// [placeholderToMessage] maps placeholder names to messages (used for nested ICU messages)
  Message(
    this.nodes,
    this.placeholders,
    this.placeholderToMessage,
    this.meaning,
    this.description,
    this.customId,
  )   : id = customId,
        messageString = serializeMessage(nodes),
        sources = nodes.isNotEmpty
            ? <MessageSpan>[
                MessageSpan(
                  filePath: nodes[0].sourceSpan.start.file.url,
                  startLine: nodes[0].sourceSpan.start.line + 1,
                  startCol: nodes[0].sourceSpan.start.col + 1,
                  endLine: nodes[nodes.length - 1].sourceSpan.end.line + 1,
                  // Upstream uses the start column here too (kept for parity).
                  endCol: nodes[0].sourceSpan.start.col + 1,
                ),
              ]
            : <MessageSpan>[];

  List<Node> nodes;
  Map<String, MessagePlaceholder> placeholders;
  Map<String, Message> placeholderToMessage;
  String meaning;
  String description;
  String customId;

  List<MessageSpan> sources;
  String id;

  /// The ids to use if there are no custom id and if `i18nLegacyMessageIdFormat` is not empty
  List<String> legacyIds = <String>[];

  String messageString;
}

/// Line and columns indexes are 1 based.
class MessageSpan {
  MessageSpan({
    required this.filePath,
    required this.startLine,
    required this.startCol,
    required this.endLine,
    required this.endCol,
  });

  String filePath;
  int startLine;
  int startCol;
  int endLine;
  int endCol;
}

abstract class Node implements I18nMeta {
  Node(this.sourceSpan);

  ParseSourceSpan sourceSpan;

  Object? visit(Visitor visitor, [Object? context]);
}

class Text extends Node {
  Text(this.value, super.sourceSpan);

  String value;

  @override
  Object? visit(Visitor visitor, [Object? context]) => visitor.visitText(this, context);
}

// TODO(vicb): do we really need this node (vs an array) ?
class Container extends Node {
  Container(this.children, super.sourceSpan);

  List<Node> children;

  @override
  Object? visit(Visitor visitor, [Object? context]) => visitor.visitContainer(this, context);
}

class Icu extends Node {
  Icu(this.expression, this.type, this.cases, ParseSourceSpan sourceSpan,
      [this.expressionPlaceholder])
      : super(sourceSpan);

  String expression;
  String type;

  /// ICU cases, keyed by case value (`=0`, `one`, `other`, `male`, ...). Iterate with
  /// [jsObjectKeys] to match the TS `Object.keys` order.
  Map<String, Node> cases;
  String? expressionPlaceholder;

  /// The ICU placeholder name (e.g. `ICU_1`) of a nested ICU message.
  ///
  /// Upstream `I18nMetaVisitor.visitExpansion` assigns an ad-hoc `name` property to the root `Icu`
  /// node of an ICU sub-message (through `icuFromI18nMessage()`, typed `IcuPlaceholder` but
  /// actually returning this `Icu`), and the template pipeline reads it back to name the ICU.
  String? name;

  @override
  Object? visit(Visitor visitor, [Object? context]) => visitor.visitIcu(this, context);
}

class TagPlaceholder extends Node {
  TagPlaceholder(
    this.tag,
    this.attrs,
    this.startName,
    this.closeName,
    this.children,
    this.isVoid,
    // TODO sourceSpan should cover all (we need a startSourceSpan and endSourceSpan)
    ParseSourceSpan sourceSpan,
    this.startSourceSpan,
    this.endSourceSpan,
  ) : super(sourceSpan);

  String tag;
  Map<String, String> attrs;
  String startName;
  String closeName;
  List<Node> children;
  bool isVoid;
  ParseSourceSpan? startSourceSpan;
  ParseSourceSpan? endSourceSpan;

  @override
  Object? visit(Visitor visitor, [Object? context]) => visitor.visitTagPlaceholder(this, context);
}

class Placeholder extends Node {
  Placeholder(this.value, this.name, super.sourceSpan);

  String value;
  String name;

  @override
  Object? visit(Visitor visitor, [Object? context]) => visitor.visitPlaceholder(this, context);
}

class IcuPlaceholder extends Node {
  IcuPlaceholder(this.value, this.name, super.sourceSpan);

  Icu value;
  String name;

  /// Used to capture a message computed from a previous processing pass (see `setI18nRefs()`).
  Message? previousMessage;

  @override
  Object? visit(Visitor visitor, [Object? context]) => visitor.visitIcuPlaceholder(this, context);
}

class BlockPlaceholder extends Node {
  BlockPlaceholder(
    this.name,
    this.parameters,
    this.startName,
    this.closeName,
    this.children,
    ParseSourceSpan sourceSpan,
    this.startSourceSpan,
    this.endSourceSpan,
  ) : super(sourceSpan);

  String name;
  List<String> parameters;
  String startName;
  String closeName;
  List<Node> children;
  ParseSourceSpan? startSourceSpan;
  ParseSourceSpan? endSourceSpan;

  @override
  Object? visit(Visitor visitor, [Object? context]) =>
      visitor.visitBlockPlaceholder(this, context);
}

abstract class Visitor {
  Object? visitText(Text text, [Object? context]);
  Object? visitContainer(Container container, [Object? context]);
  Object? visitIcu(Icu icu, [Object? context]);
  Object? visitTagPlaceholder(TagPlaceholder ph, [Object? context]);
  Object? visitPlaceholder(Placeholder ph, [Object? context]);
  Object? visitIcuPlaceholder(IcuPlaceholder ph, [Object? context]);
  Object? visitBlockPlaceholder(BlockPlaceholder ph, [Object? context]);
}

/// Clone the AST
class CloneVisitor implements Visitor {
  @override
  Text visitText(Text text, [Object? context]) => Text(text.value, text.sourceSpan);

  @override
  Container visitContainer(Container container, [Object? context]) {
    final children = [for (final n in container.children) n.visit(this, context)! as Node];
    return Container(children, container.sourceSpan);
  }

  @override
  Icu visitIcu(Icu icu, [Object? context]) {
    final cases = <String, Node>{};
    for (final key in jsObjectKeys(icu.cases)) {
      cases[key] = icu.cases[key]!.visit(this, context)! as Node;
    }
    return Icu(icu.expression, icu.type, cases, icu.sourceSpan, icu.expressionPlaceholder);
  }

  @override
  TagPlaceholder visitTagPlaceholder(TagPlaceholder ph, [Object? context]) {
    final children = [for (final n in ph.children) n.visit(this, context)! as Node];
    return TagPlaceholder(ph.tag, ph.attrs, ph.startName, ph.closeName, children, ph.isVoid,
        ph.sourceSpan, ph.startSourceSpan, ph.endSourceSpan);
  }

  @override
  Placeholder visitPlaceholder(Placeholder ph, [Object? context]) =>
      Placeholder(ph.value, ph.name, ph.sourceSpan);

  @override
  IcuPlaceholder visitIcuPlaceholder(IcuPlaceholder ph, [Object? context]) =>
      IcuPlaceholder(ph.value, ph.name, ph.sourceSpan);

  @override
  BlockPlaceholder visitBlockPlaceholder(BlockPlaceholder ph, [Object? context]) {
    final children = [for (final n in ph.children) n.visit(this, context)! as Node];
    return BlockPlaceholder(ph.name, ph.parameters, ph.startName, ph.closeName, children,
        ph.sourceSpan, ph.startSourceSpan, ph.endSourceSpan);
  }
}

/// Visit all the nodes recursively
class RecurseVisitor implements Visitor {
  @override
  Object? visitText(Text text, [Object? context]) => null;

  @override
  Object? visitContainer(Container container, [Object? context]) {
    for (final child in container.children) {
      child.visit(this);
    }
    return null;
  }

  @override
  Object? visitIcu(Icu icu, [Object? context]) {
    for (final k in jsObjectKeys(icu.cases)) {
      icu.cases[k]!.visit(this);
    }
    return null;
  }

  @override
  Object? visitTagPlaceholder(TagPlaceholder ph, [Object? context]) {
    for (final child in ph.children) {
      child.visit(this);
    }
    return null;
  }

  @override
  Object? visitPlaceholder(Placeholder ph, [Object? context]) => null;

  @override
  Object? visitIcuPlaceholder(IcuPlaceholder ph, [Object? context]) => null;

  @override
  Object? visitBlockPlaceholder(BlockPlaceholder ph, [Object? context]) {
    for (final child in ph.children) {
      child.visit(this);
    }
    return null;
  }
}

/// Serialize the message to the Localize backtick string format that would appear in compiled
/// code.
String serializeMessage(List<Node> messageNodes) {
  final visitor = _LocalizeMessageStringVisitor();
  final buffer = StringBuffer();
  for (final n in messageNodes) {
    n.visit(visitor, buffer);
  }
  return buffer.toString();
}

/// Writes into the [StringBuffer] passed as context (TS builds and joins intermediate strings;
/// the produced text is identical).
class _LocalizeMessageStringVisitor implements Visitor {
  @override
  Object? visitText(Text text, [Object? context]) {
    (context! as StringBuffer).write(text.value);
    return null;
  }

  @override
  Object? visitContainer(Container container, [Object? context]) {
    for (final child in container.children) {
      child.visit(this, context);
    }
    return null;
  }

  @override
  Object? visitIcu(Icu icu, [Object? context]) {
    final out = context! as StringBuffer;
    out
      ..write('{')
      // TS interpolates `undefined` when the ICU has no expression placeholder.
      ..write(jsUndefinedToString(icu.expressionPlaceholder))
      ..write(', ')
      ..write(icu.type)
      ..write(', ');
    var first = true;
    for (final k in jsObjectKeys(icu.cases)) {
      if (!first) out.write(' ');
      first = false;
      out
        ..write(k)
        ..write(' {');
      icu.cases[k]!.visit(this, out);
      out.write('}');
    }
    out.write('}');
    return null;
  }

  @override
  Object? visitTagPlaceholder(TagPlaceholder ph, [Object? context]) {
    final out = context! as StringBuffer;
    out
      ..write(r'{$')
      ..write(ph.startName)
      ..write('}');
    for (final child in ph.children) {
      child.visit(this, out);
    }
    out
      ..write(r'{$')
      ..write(ph.closeName)
      ..write('}');
    return null;
  }

  @override
  Object? visitPlaceholder(Placeholder ph, [Object? context]) {
    (context! as StringBuffer)
      ..write(r'{$')
      ..write(ph.name)
      ..write('}');
    return null;
  }

  @override
  Object? visitIcuPlaceholder(IcuPlaceholder ph, [Object? context]) {
    (context! as StringBuffer)
      ..write(r'{$')
      ..write(ph.name)
      ..write('}');
    return null;
  }

  @override
  Object? visitBlockPlaceholder(BlockPlaceholder ph, [Object? context]) {
    final out = context! as StringBuffer;
    out
      ..write(r'{$')
      ..write(ph.startName)
      ..write('}');
    for (final child in ph.children) {
      child.visit(this, out);
    }
    out
      ..write(r'{$')
      ..write(ph.closeName)
      ..write('}');
    return null;
  }
}
