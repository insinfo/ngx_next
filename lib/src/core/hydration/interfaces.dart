// Port of angular/packages/core/src/hydration/interfaces.ts and the
// constants of utils.ts / skip_hydration.ts / tokens.ts.
//
// Serialized hydration data is plain JSON (it travels in TransferState). In
// Angular, node indexes are TNode indexes; in ngx they are creation indexes:
// the position of a node among the nodes a view's generated `createView()`
// creates (the order of `createElement` / `createText` / `createComment`
// calls), identical on the server and in the browser for the same
// compiled template.

/// Attribute holding the index of a component view's serialized data in
/// [nghDataKey] (Angular's `NGH_ATTR_NAME`).
const String nghAttrName = 'ngh';

/// TransferState key of the serialized views (Angular's `NGH_DATA_KEY`).
const String nghDataKey = '__nghData__';

/// TransferState key of the serialized `@defer` blocks with hydrate
/// triggers (Angular's `NGH_DEFER_BLOCKS_KEY`).
const String nghDeferBlocksKey = '__nghDeferData__';

/// Attribute skipping the hydration of a component and its subtree
/// (Angular's `SKIP_HYDRATION_ATTR_NAME`).
const String skipHydrationAttrName = 'ngSkipHydration';

/// Lowercase form of [skipHydrationAttrName] (HTML attribute names are
/// case-insensitive; the DOM stores them lowercased).
const String skipHydrationAttrNameLowerCase = 'ngskiphydration';

/// Comment inserted as the first child of `<body>` by the server, used to
/// detect HTML altered by a CDN or a proxy (Angular's
/// `SSR_CONTENT_INTEGRITY_MARKER`).
const String ssrContentIntegrityMarker = 'nghm';

/// Attribute of the `<body>` of the pages rendered only by the browser
/// (Angular's `CLIENT_RENDER_MODE_FLAG`, "client mode"): the lack of hydration
/// data is expected.
const String clientRenderModeFlag = 'ngcm';

/// Attribute linking an element with `jsaction` to its `@defer` block
/// (Angular's `DEFER_BLOCK_SSR_ID_ATTRIBUTE`).
const String deferBlockSsrIdAttribute = 'ngb';

/// Markers of text nodes that the HTML serialization would lose
/// (Angular's `TextNodeMarker`).
abstract final class TextNodeMarker {
  /// An empty text node (it would not exist after parsing the HTML).
  static const String emptyNode = 'ngetn';

  /// A separator between two adjacent text nodes (they would be merged by
  /// the HTML parser).
  static const String separator = 'ngtns';
}

// Keys of a serialized view (Angular's `SerializedView`).

/// Number of root nodes of `<ng-container>`s, by creation index.
const String elementContainersKey = 'e';

/// Ids of the `<ng-template>`s declared in the view, by creation index.
const String templatesKey = 't';

/// Views of the containers anchored in the view, by creation index (of the
/// anchor comment, or of the element for containers created by injecting
/// `ViewContainerRef` on an element).
const String containersKey = 'c';

/// Number of consecutive identical views (`@for` items).
const String multiplierKey = 'x';

/// Number of root nodes of a view in a container.
const String numRootNodesKey = 'r';

/// Template id of a view in a container.
const String templateIdKey = 'i';

/// Paths to nodes whose location cannot be predicted, by creation index.
const String nodesKey = 'n';

/// Creation indexes of nodes that are not in the DOM (content no slot
/// projects).
const String disconnectedNodesKey = 'd';

/// Current cases of the ICUs of each i18n block of the view (Angular's
/// `I18N_DATA`), in creation order.
const String i18nDataKey = 'l';

/// Id of the `@defer` block a view belongs to (incremental hydration).
const String deferBlockIdKey = 'di';

/// State of a `@defer` block (index of `DeferBlockState`).
const String deferBlockStateKey = 's';

/// Parent block id of a serialized `@defer` block.
const String deferParentBlockIdKey = 'p';

/// Hydrate triggers of a serialized `@defer` block.
const String deferHydrateTriggersKey = 't';

/// Reference of a path: the first node of the view's DOM segment (the host's
/// first child for component views).
const String referenceNodeSegment = 's';

/// Steps of a path (Angular's `NodeNavigationStep`).
const String navigationStepFirstChild = 'f';
const String navigationStepNextSibling = 'n';

/// Template id of the views of a component created with
/// `ViewContainerRef.createComponent` (followed by the component id).
const String componentTemplateIdPrefix = 'c';

/// `@defer` hydrate trigger kinds (Angular's `DeferBlockTrigger`).
abstract final class DeferBlockTrigger {
  static const int idle = 0;
  static const int immediate = 1;
  static const int viewport = 2;
  static const int interaction = 3;
  static const int hover = 4;
  static const int timer = 5;
  static const int when = 6;
  static const int never = 7;
}

/// Details of a `hydrate on timer` / `hydrate on viewport` trigger (Angular's
/// `HydrateTriggerDetails`).
class HydrateTriggerDetails {
  const HydrateTriggerDetails.timer(int this.delay) : intersectionObserverOptions = null;
  const HydrateTriggerDetails.viewport(this.intersectionObserverOptions) : delay = null;

  final int? delay;
  final Map<String, Object?>? intersectionObserverOptions;
}

/// Hydration data of a view, read from the serialized data (Angular's
/// `DehydratedView`).
class DehydratedView {
  DehydratedView(this.data, this.firstChild);

  /// The serialized view.
  final Map<String, Object?> data;

  /// The first node of the view's DOM segment (null when the view has no
  /// root node).
  Object? firstChild;

  /// The parent node of the view's DOM segment.
  Object? parent;

  /// Template id (views in containers).
  String? get templateId => data[templateIdKey] as String?;

  /// Number of root nodes (views in containers).
  int get numRootNodes => (data[numRootNodesKey] as num?)?.toInt() ?? 0;

  /// The `@defer` block id, for views of blocks with hydrate triggers.
  String? get deferBlockId => data[deferBlockIdKey] as String?;

  /// The serialized `@defer` block state, for views of `@defer` blocks.
  int? get deferBlockState => (data[deferBlockStateKey] as num?)?.toInt();

  Set<int>? _disconnected;

  /// Creation indexes of the nodes that were not in the DOM.
  Set<int> get disconnectedNodes => _disconnected ??= {
        for (final i in (data[disconnectedNodesKey] as List<Object?>?) ?? const <Object?>[]) (i! as num).toInt(),
      };

  /// The path to the node with creation index [index], if serialized.
  String? pathTo(int index) => _entry<String>(nodesKey, index);

  /// The number of root nodes of the `<ng-container>` with creation index
  /// [index].
  int? elementContainerSize(int index) => _entry<num>(elementContainersKey, index)?.toInt();

  /// The serialized views of the container anchored at [index].
  List<Map<String, Object?>>? containerViews(int index) =>
      _entry<List<Object?>>(containersKey, index)?.cast<Map<String, Object?>>();

  /// The template id of the `<ng-template>` with creation index [index].
  String? templateIdAt(int index) => _entry<String>(templatesKey, index);

  T? _entry<T>(String key, int index) {
    final map = data[key] as Map<String, Object?>?;
    if (map == null) return null;
    return map['$index'] as T?;
  }
}

/// Number of DOM nodes taken by the serialized [views] of a container
/// (Angular's `calcSerializedContainerSize`).
int serializedContainerSize(List<Map<String, Object?>> views) {
  var size = 0;
  for (final v in views) {
    size += ((v[numRootNodesKey] as num?)?.toInt() ?? 0) * ((v[multiplierKey] as num?)?.toInt() ?? 1);
  }
  return size;
}

/// Error thrown when the DOM does not match what hydration expects
/// (Angular's `HYDRATION_NODE_MISMATCH`, NG0500, and related errors).
class HydrationMismatchError extends Error {
  HydrationMismatchError(this.code, this.message);
  final int code;
  final String message;
  @override
  String toString() => 'NG0$code: $message';
}
