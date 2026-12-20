// Port of less.js `lib/less/visitors/import-visitor.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../import_manager.dart';
import '../less_error.dart';
import '../tree/atrule.dart';
import '../tree/declaration.dart';
import '../tree/import.dart';
import '../tree/media.dart';
import '../tree/node.dart';
import 'import_sequencer.dart';
import 'visitor.dart';

/// Loads the files of the imports of a tree, and of those files.
class ImportVisitor extends Visitor {
  ImportVisitor(this._importer);

  final ImportManager _importer;
  Context _context = Context();

  /// The files whose rules were output, by an import without `multiple`.
  final Set<String> _onceFileDetection = {};

  /// The files being imported or that were.
  final Set<String> _recursionDetector = {};
  late final ImportSequencer _sequencer = ImportSequencer(_onSequencerEmpty);
  bool _isFinished = false;
  bool _isDone = false;
  LessError? _error;

  /// Throws the error of the imports, if there is one.
  void run(Node root) {
    try {
      // process the contents
      visit(root);
    } on LessError catch (e) {
      _error = e;
    }
    _isFinished = true;
    _sequencer.tryRun();
    while (!_isDone && _importer.loadNext()) {}
    if (_error != null) throw _error!;
  }

  void _onSequencerEmpty() {
    if (_isFinished) _isDone = true;
  }

  @override
  Node? enter(Node node) {
    final frames = _context.frames;
    switch (node.type) {
      case NodeType.import:
        _visitImport(node as Import);
        visitDeeper = false;
      case NodeType.declaration:
        if ((node as Declaration).valueNode.type == NodeType.detachedRuleset) {
          frames.insert(0, node);
        } else {
          visitDeeper = false;
        }
      case NodeType.atRule:
        // Upstream removes a frame for every at-rule, also for those that do not
        // add one (without a value and a block).
        final atRule = node as AtRule;
        final declarations = atRule.declarations;
        if (atRule.value == null && declarations != null && declarations.isNotEmpty && !atRule.isRooted) {
          frames.insert(0, declarations[0]);
        } else if (atRule.value != null ||
            (declarations != null && declarations.isNotEmpty) ||
            (atRule.rules != null && atRule.rules!.isNotEmpty)) {
          frames.insert(0, atRule);
        }
      case NodeType.mixinDefinition:
      case NodeType.ruleset:
        frames.insert(0, node);
      case NodeType.media:
        frames.insert(0, (node as Media).rules![0]);
      default:
    }
    return node;
  }

  @override
  void leave(Node? node, NodeType type) {
    switch (type) {
      case NodeType.declaration when (node as Declaration).valueNode.type != NodeType.detachedRuleset:
        return;
      case NodeType.declaration:
      case NodeType.atRule:
      case NodeType.mixinDefinition:
      case NodeType.ruleset:
      case NodeType.media:
        if (_context.frames.isNotEmpty) _context.frames.removeAt(0);
      default:
    }
  }

  void _visitImport(Import node) {
    if (node.css == true && !node.options.inline) return;
    final context = Context.eval(_context, [..._context.frames]);
    final importParent = context.frames[0];
    if (node.isVariableImport) {
      _sequencer.addVariableImport(() => _processImportNode(node, context, importParent));
    } else {
      _processImportNode(node, context, importParent);
    }
  }

  void _processImportNode(Import node, Context context, Node importParent) {
    Import? evald;
    try {
      evald = node.evalForImport(context);
    } on LessError catch (e) {
      _locate(e, node);
      // attempt to eval properly and treat as css
      node.css = true;
      // if that fails, this error will be thrown
      node.error = e;
    }

    if (evald == null || (evald.css == true && !evald.options.inline)) {
      if (_isFinished) _sequencer.tryRun();
      return;
    }
    if (evald.options.multiple) context.importMultiple = true;

    // try appending if we haven't determined if it is css or not
    final tryAppendExtension = evald.css == null;

    final rules = importParent.nodeRules!;
    for (var i = 0; i < rules.length; i++) {
      if (identical(rules[i], node)) {
        rules[i] = evald;
        break;
      }
    }

    final import = evald;
    final ready = _sequencer.addImport();
    _importer.push(
        import.pathText!,
        import.fileInfo,
        import.options,
        tryAppendExtension: tryAppendExtension,
        (imported) => ready(() => _onImported(import, context, imported)));
  }

  static void _locate(LessError e, Import node) {
    if (e.filename == null) {
      e.index = node.index;
      e.filename = node.fileInfo.filename;
    }
  }

  void _onImported(Import node, Context context, ImportedFile imported) {
    final ImportedFile(:error, :root, :fullPath) = imported;
    if (error != null) {
      _locate(error, node);
      _error = error;
    }

    final duplicateImport = imported.isRoot || _recursionDetector.contains(fullPath);
    if (!context.importMultiple) {
      if (duplicateImport) {
        node.skip = true;
      } else {
        node.skipWhen = () => !_onceFileDetection.add('$fullPath');
      }
    }
    if (fullPath == null && node.options.optional) node.skip = true;

    if (root != null) {
      node.root = root;
      node.importedFilename = fullPath;
      if (root is Node && fullPath != null && (context.importMultiple || !duplicateImport)) {
        _recursionDetector.add(fullPath);
        final oldContext = _context;
        _context = context;
        try {
          visit(root);
        } on LessError catch (e) {
          _error = e;
        }
        _context = oldContext;
      }
    }
    if (_isFinished) _sequencer.tryRun();
  }
}
