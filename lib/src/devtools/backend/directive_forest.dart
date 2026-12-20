// Port of ng-devtools-backend/src/lib/directive-forest/ (index.ts,
// tree-strategies/render-tree.ts, identity-tracker, manager.ts).
//
// The forest is extracted from the rendered DOM with the dev-mode discovery
// utilities (Angular's RTreeStrategy), so projected content and embedded
// views appear where they are rendered.
import '../../core/debug/debug.dart';
import '../../core/di/injector.dart' show Injector;
import '../protocol/messages.dart' as p;
import 'config.dart';
import 'state_serializer.dart' show serializeValue;

class DirectiveInstanceType {
  const DirectiveInstanceType(this.instance, this.name);

  final Object instance;
  final String name;
}

class ComponentInstanceType extends DirectiveInstanceType {
  const ComponentInstanceType(super.instance, super.name, {required this.isElement});

  final bool isElement;
}

/// A node of the directive forest (Angular's `ComponentTreeNode` /
/// `IndexedNode`).
class ComponentTreeNode {
  ComponentTreeNode({
    this.tagName,
    this.component,
    this.directives,
    List<ComponentTreeNode>? children,
    this.nativeElement,
    this.hydration,
    this.controlFlowBlock,
    this.isStatic = false,
    this.injector,
    this.position = const [],
  }) : children = children ?? [];

  final String? tagName;
  ComponentInstanceType? component;
  final List<DirectiveInstanceType>? directives;
  final List<ComponentTreeNode> children;
  final Object? nativeElement;
  final p.Json? hydration;

  /// The `@for` or `@defer` block (Angular's `ControlFlowBlock`); null for
  /// elements.
  final p.Json? controlFlowBlock;
  final bool isStatic;
  final Injector? injector;

  /// Set by indexing.
  final p.ElementPosition position;
}

/// Root elements of the inspected applications: host elements of root
/// components (created without a parent view), excluding roots rendered
/// inside another root (Angular's `getRootElements`).
List<Object> getRootElements() {
  final adapter = debugNodeAdapter;
  final hosts = [
    for (final ref in debugLiveComponents)
      if (ref.parentView == null && !ref.componentView.destroyed) ref.hostElement
  ];
  bool nestedInOtherRoot(Object el) {
    var parent = adapter.parentNode(el);
    while (parent != null) {
      for (final h in hosts) {
        if (adapter.isSameNode(h, parent)) return true;
      }
      parent = adapter.parentNode(parent);
    }
    return false;
  }

  return [for (final h in hosts) if (!nestedInOtherRoot(h)) h];
}

/// Builds the directive forest (Angular's `buildDirectiveForest`).
List<ComponentTreeNode> buildDirectiveForest({bool Function(Object element)? isCustomElement}) {
  final result = <ComponentTreeNode>[];
  final roots = getRootElements();
  for (var i = 0; i < roots.length; i++) {
    _TreeExtraction(i, isCustomElement ?? (_) => false, _enabledBlocks(roots[i])).extract(roots[i], result);
  }
  return result;
}

p.Json? _hydrationStatus(Object node) {
  final adapter = debugNodeAdapter;
  if (adapter.nodeType(node) != 1) return null;
  final ngh = adapter.getAttribute(node, 'ngh');
  if (ngh != null && ngh.isNotEmpty) return {'status': 'dehydrated'};
  final info = debugContextOf(node)?.hydration;
  if (info == null) return null;
  return {
    'status': info.status.name,
    if (info.status == DebugHydrationStatus.mismatched) ...{
      'expectedNodeDetails': info.expectedNodeDetails,
      'actualNodeDetails': info.actualNodeDetails,
    },
  };
}

/// The control flow blocks under [root] shown in the tree (Angular's
/// `blocksFilter`).
List<ControlFlowBlock> _enabledBlocks(Object root) {
  final config = getConfig();
  final showFor = config[p.DevtoolsConfigKeys.forBlocks];
  final showDefer = config[p.DevtoolsConfigKeys.deferBlocks];
  if (!showFor && !showDefer) return const [];
  return [
    for (final block in getControlFlowBlocks(root))
      if (block is DeferBlockData ? showDefer : showFor) block
  ];
}

/// Port of `mapToDevtoolsControlFlowModel`.
p.Json _blockToJson(ControlFlowBlock block, int index, int rootId) {
  switch (block) {
    case ForLoopBlockData():
      return {
        'id': 'forId-$rootId-$index',
        'type': p.ControlFlowBlockType.forBlock.index,
        'hasEmptyBlock': block.hasEmptyBlock,
        'items': [for (final item in block.items) serializeValue(item, 5).toJson()],
        'trackExpression': block.trackExpression,
      };
    case DeferBlockData():
      final triggers = <String, List<String>>{'defer': [], 'hydrate': [], 'prefetch': []};
      for (final trigger in block.triggers) {
        final kind = trigger.startsWith('hydrate') ? 'hydrate' : trigger.startsWith('prefetch') ? 'prefetch' : 'defer';
        triggers[kind]!.add(trigger);
      }
      return {
        'id': 'deferId-$rootId-$index',
        'type': p.ControlFlowBlockType.defer.index,
        'state': block.state,
        'renderedBlock': switch (block.state) {
          'complete' => 'defer',
          'initial' => null,
          final state => state,
        },
        'triggers': triggers,
        'blocks': {
          'hasErrorBlock': block.hasErrorBlock,
          'placeholderBlock': {
            'exists': block.placeholderBlock.exists,
            'minimumTime': block.placeholderBlock.minimumTime,
          },
          'loadingBlock': {
            'exists': block.loadingBlock.exists,
            'minimumTime': block.loadingBlock.minimumTime,
            'afterTime': block.loadingBlock.afterTime,
          },
        },
      };
  }
}

/// Extracts the tree of a root element (Angular's `extractViewTree`).
class _TreeExtraction {
  _TreeExtraction(this._rootId, this._isCustomElement, this._blocks);

  final int _rootId;
  final bool Function(Object) _isCustomElement;

  /// The blocks, in the order the traversal meets them.
  final List<ControlFlowBlock> _blocks;
  int _currentBlock = 0;

  /// The nodes already shown in a block.
  final List<Object> _nodesToSkip = [];

  final DebugNodeAdapter _adapter = debugNodeAdapter;

  bool _skips(Object node) => _nodesToSkip.any((n) => _adapter.isSameNode(n, node));

  void extract(Object domNode, List<ComponentTreeNode> result) {
    if (!_adapter.isNode(domNode)) return;
    if (_startsBlock(domNode)) {
      _groupBlockChildren(result);
      return;
    }
    _extractNode(domNode, result);
  }

  /// Whether [node] is the first node of the current block, or its host when
  /// it renders nothing.
  bool _startsBlock(Object node) {
    if (_currentBlock >= _blocks.length) return false;
    final block = _blocks[_currentBlock];
    return _adapter.isSameNode(node, block.hostNode) ||
        block.rootNodes.isNotEmpty && _adapter.isSameNode(node, block.rootNodes.first);
  }

  void _groupBlockChildren(List<ComponentTreeNode> result) {
    final block = _blocks[_currentBlock++];
    // The nested blocks advance it.
    final index = _currentBlock;
    final children = <ComponentTreeNode>[];
    for (final child in block.rootNodes) {
      if (!_skips(child)) extract(child, children);
    }
    if (children.isEmpty && block.rootNodes.isNotEmpty) {
      children.add(ComponentTreeNode(tagName: '<html_content>', isStatic: true));
    }
    _nodesToSkip.addAll(block.rootNodes);
    result.add(ComponentTreeNode(
      children: children,
      directives: const [],
      tagName: block is DeferBlockData ? '@defer' : '@for',
      controlFlowBlock: _blockToJson(block, index, _rootId),
    ));
  }


  void _extractNode(Object domNode, List<ComponentTreeNode> result) {
    final adapter = _adapter;
    final isElement = adapter.nodeType(domNode) == 1;
    final directives = getDirectives(domNode);
    if (directives.isEmpty && !isElement) return;
    final node = ComponentTreeNode(
      directives: [for (final d in directives) DirectiveInstanceType(d, debugClassNameOf(d))],
      tagName: adapter.nodeName(domNode).toLowerCase(),
      nativeElement: domNode,
      hydration: _hydrationStatus(domNode),
    );
    if (!isElement) {
      result.add(node);
      return;
    }
    final isDehydrated = node.hydration?['status'] == 'dehydrated';
    final component = getComponent(domNode);
    if (component != null) {
      node.component = ComponentInstanceType(
        component,
        getDirectiveMetadata(component)?.name ?? node.tagName!,
        isElement: _isCustomElement(domNode),
      );
    }
    final displayable = component != null || directives.isNotEmpty || isDehydrated;
    if (displayable) result.add(node);
    final childrenResult = displayable ? node.children : result;
    for (final child in adapter.childNodes(domNode)) {
      if (!_skips(child)) extract(child, childrenResult);
    }
  }
}

/// The node at [position], or null (Angular's `queryDirectiveForest`).
ComponentTreeNode? queryDirectiveForest(p.ElementPosition position, List<ComponentTreeNode> forest) {
  if (position.isEmpty) return null;
  ComponentTreeNode? node;
  var current = forest;
  for (final i in position) {
    if (i < 0 || i >= current.length) return null;
    node = current[i];
    current = node.children;
  }
  if (node?.controlFlowBlock != null) return null;
  return node;
}

/// The element at [position] (Angular's `findNodeInForest`).
Object? findNodeInForest(p.ElementPosition position, List<ComponentTreeNode> forest) {
  final el = queryDirectiveForest(position, forest)?.nativeElement;
  return el != null && debugNodeAdapter.nodeType(el) == 1 ? el : null;
}

ComponentTreeNode _indexTree(ComponentTreeNode node, int idx, List<int> parentPosition) {
  final position = [...parentPosition, idx];
  final indexed = ComponentTreeNode(
    position: position,
    tagName: node.tagName,
    component: node.component,
    directives: node.directives,
    nativeElement: node.nativeElement,
    hydration: node.hydration,
    controlFlowBlock: node.controlFlowBlock,
    injector: node.injector,
    isStatic: node.isStatic,
  );
  for (var i = 0; i < node.children.length; i++) {
    indexed.children.add(_indexTree(node.children[i], i, position));
  }
  return indexed;
}

/// Assigns positions (Angular's `indexForest`).
List<ComponentTreeNode> indexForest(List<ComponentTreeNode> forest) =>
    [for (var i = 0; i < forest.length; i++) _indexTree(forest[i], i, const [])];

/// A directive/component instance found or lost by an indexing pass.
typedef IndexedDirective = ({Object directive, bool isComponent});

class IndexingOutput {
  IndexingOutput(this.newNodes, this.removedNodes, this.indexedForest, this.directiveForest);

  final List<IndexedDirective> newNodes;
  final List<IndexedDirective> removedNodes;
  final List<ComponentTreeNode> indexedForest;
  final List<ComponentTreeNode> directiveForest;
}

/// Port of `IdentityTracker`: stable numeric ids for directive instances.
class IdentityTracker {
  int _counter = 0;
  Map<Object, p.ElementPosition> _positions = Map.identity();
  Map<Object, int> _ids = Map.identity();
  Map<Object, bool> isComponent = Map.identity();
  final Set<Object> _pendingRemovals = Set.identity();

  /// 'normal' or 'preservation' (keep removed directives while profiling).
  String _mode = 'normal';

  p.ElementPosition? getDirectivePosition(Object dir) => _positions[dir];

  int? getDirectiveId(Object dir) => _ids[dir];

  bool hasDirective(Object dir) => _ids.containsKey(dir);

  void selectMode(String mode) {
    _mode = mode;
    if (mode != 'preservation') _flushPendingRemovals();
  }

  IndexingOutput index(List<ComponentTreeNode> directiveForest) {
    final indexedForest = indexForest(directiveForest);
    final newNodes = <IndexedDirective>[];
    final removedNodes = <IndexedDirective>[];
    final allNodes = Set<Object>.identity();
    for (final root in indexedForest) {
      _indexInternal(root, newNodes, allNodes);
    }
    for (final dir in _ids.keys.toList()) {
      if (allNodes.contains(dir)) continue;
      removedNodes.add((directive: dir, isComponent: isComponent[dir] ?? false));
      if (_mode == 'preservation') {
        _pendingRemovals.add(dir);
      } else {
        _cleanup(dir);
      }
    }
    return IndexingOutput(newNodes, removedNodes, indexedForest, directiveForest);
  }

  void _indexInternal(ComponentTreeNode node, List<IndexedDirective> newNodes, Set<Object> allNodes) {
    final component = node.component;
    if (component != null) {
      allNodes.add(component.instance);
      isComponent[component.instance] = true;
      _indexNode(component.instance, node.position, newNodes);
    }
    for (final dir in node.directives ?? const <DirectiveInstanceType>[]) {
      allNodes.add(dir.instance);
      isComponent[dir.instance] = false;
      _indexNode(dir.instance, node.position, newNodes);
    }
    final block = node.controlFlowBlock;
    if (block != null) _indexNode(block, node.position, newNodes);
    for (final child in node.children) {
      _indexInternal(child, newNodes, allNodes);
    }
  }

  void _indexNode(Object directive, p.ElementPosition position, List<IndexedDirective> newNodes) {
    _positions[directive] = position;
    if (!_ids.containsKey(directive)) {
      newNodes.add((directive: directive, isComponent: isComponent[directive] ?? false));
      _ids[directive] = _counter++;
    }
  }

  void _cleanup(Object dir) {
    _ids.remove(dir);
    _positions.remove(dir);
    isComponent.remove(dir);
  }

  void _flushPendingRemovals() {
    _pendingRemovals.forEach(_cleanup);
    _pendingRemovals.clear();
  }

  void destroy() {
    _positions = Map.identity();
    _ids = Map.identity();
    isComponent = Map.identity();
    _pendingRemovals.clear();
    _mode = 'normal';
  }
}

/// Port of `DirectiveForestManager`.
class DirectiveForestManager {
  DirectiveForestManager({this.isCustomElement});

  final bool Function(Object element)? isCustomElement;
  final IdentityTracker tracker = IdentityTracker();
  List<ComponentTreeNode> _forest = [];
  List<ComponentTreeNode> _indexedForest = [];
  final List<void Function(IndexingOutput)> _callbacks = [];

  p.ElementPosition? getDirectivePosition(Object dir) => tracker.getDirectivePosition(dir);

  int? getDirectiveId(Object dir) => tracker.getDirectiveId(dir);

  List<ComponentTreeNode> getIndexedDirectiveForest() => _indexedForest;

  List<ComponentTreeNode> getDirectiveForest() => _forest;

  void indexForest() {
    final output = tracker.index(buildDirectiveForest(isCustomElement: isCustomElement));
    _indexedForest = output.indexedForest;
    _forest = output.directiveForest;
    for (final cb in List.of(_callbacks)) {
      cb(output);
    }
  }

  void Function() onIndexForest(void Function(IndexingOutput output) cb) {
    _callbacks.add(cb);
    return () => _callbacks.remove(cb);
  }
}
