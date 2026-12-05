// View and content queries.
//
// Ports angular/packages/core/src/linker/query_list.ts (QueryList),
// render3/queries/query.ts (the runtime half of LQuery: dirty tracking and
// result refresh, `ɵɵqueryRefresh`), render3/queries/query_reactive.ts
// (signal queries) and authoring/queries.ts (`viewChild`, `viewChildren`,
// `contentChild`, `contentChildren`), plus the `@ViewChild`-style decorators.
//
// Matching happens at compile time: the ngx compiler knows every node of a
// template and which directives, references and tokens it carries, so it
// emits, per query, a collector walking the matched nodes in document order
// and descending into the embedded views of control-flow blocks and
// `<ng-template>`s that can contain matches. At runtime a [Query] only keeps
// the results, re-collects them when an embedded view that may contain
// matches is inserted, moved or removed ([Query.setDirty]), and feeds the
// [QueryList] / query signal of the directive.
import 'dart:async';
import 'dart:collection';

import '../signals/api.dart' show Signal, WritableSignal, computed, signal;
import '../signals/primitives/graph.dart' show setActiveConsumer;
import 'view.dart' show ElementRef, View;

// ---------------------------------------------------------------------------
// QueryList
// ---------------------------------------------------------------------------

/// An unmodifiable list of items that Angular keeps up to date when the state
/// of the application changes (Angular's `QueryList`).
///
/// The type of object that `@ViewChildren`, `@ContentChildren` and the
/// `QueryList` of a query provide. It is iterable, and [changes] emits after
/// the results changed.
class QueryList<T> extends IterableBase<T> {
  QueryList({bool emitDistinctChangesOnly = false}) : _emitDistinctChangesOnly = emitDistinctChangesOnly;

  final bool _emitDistinctChangesOnly;
  bool _dirty = true;
  void Function()? _onDirty;
  List<T> _results = <T>[];
  bool _changesDetected = false;
  StreamController<QueryList<T>>? _changes;

  /// Whether the results are stale and must be recomputed.
  bool get dirty => _dirty;

  /// Emits this list each time its results change (each refresh when the
  /// list was created with `emitDistinctChangesOnly: false`).
  Stream<QueryList<T>> get changes =>
      (_changes ??= StreamController<QueryList<T>>.broadcast(sync: true)).stream;

  @override
  Iterator<T> get iterator => _results.iterator;

  @override
  int get length => _results.length;

  @override
  bool get isEmpty => _results.isEmpty;

  @override
  bool get isNotEmpty => _results.isNotEmpty;

  /// The item at [index], or null when out of range (Angular's `get`).
  T? get(int index) => index >= 0 && index < _results.length ? _results[index] : null;

  /// A copy of the results.
  List<T> toArray() => List<T>.of(_results);

  @override
  List<T> toList({bool growable = true}) => List<T>.of(_results, growable: growable);

  /// Whether the last [reset] changed the results.
  bool get changesDetected => _changesDetected;

  /// Updates the stored results to [resultsTree], flattening nested lists.
  /// Items are compared with [identityAccessor] (default: the item itself;
  /// query results compare [ElementRef]s by their native element).
  void reset(Iterable<Object?> resultsTree, [Object? Function(Object? value)? identityAccessor]) {
    _dirty = false;
    final flat = <T>[];
    _flatten(resultsTree, flat);
    if (_changesDetected = !_arrayEquals(_results, flat, identityAccessor)) {
      _results = flat;
    }
  }

  static void _flatten<T>(Iterable<Object?> tree, List<T> out) {
    for (final item in tree) {
      if (item is List && item is! T) {
        _flatten<T>(item, out);
      } else {
        out.add(item as T);
      }
    }
  }

  static bool _arrayEquals(List<Object?> a, List<Object?> b, Object? Function(Object? value)? identityAccessor) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      var x = a[i];
      var y = b[i];
      if (identityAccessor != null) {
        x = identityAccessor(x);
        y = identityAccessor(y);
      }
      if (!_objectIs(x, y)) return false;
    }
    return true;
  }

  /// Triggers a change event by emitting on [changes].
  void notifyOnChanges() {
    final c = _changes;
    if (c != null && (_changesDetected || !_emitDistinctChangesOnly)) c.add(this);
  }

  /// Called with each [setDirty] (used by query signals).
  void onDirty(void Function() callback) => _onDirty = callback;

  /// Marks the results stale.
  void setDirty() {
    _dirty = true;
    _onDirty?.call();
  }

  /// Completes [changes].
  void destroy() {
    final c = _changes;
    if (c != null && !c.isClosed) c.close();
  }

  @override
  String toString() => _results.toString();
}

/// `Object.is`: identity, except that equal strings and numbers (primitives
/// in JavaScript) are the same.
bool _objectIs(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String && b is String) return a == b;
  if (a is num && b is num) return a == b || (a.isNaN && b.isNaN);
  return false;
}

/// Angular's `unwrapElementRef`: query results compare element refs by
/// their native element.
Object? unwrapElementRef(Object? value) => value is ElementRef ? value.nativeElement : value;

// ---------------------------------------------------------------------------
// Query (runtime state of one query of one directive instance)
// ---------------------------------------------------------------------------

/// The runtime state of one query of one directive or component instance
/// (Angular's `LQuery`). Created by generated code with a collector that
/// appends the current matches, in document order.
final class Query<T> {
  Query(this._collect, {bool emitDistinctChangesOnly = true})
      : list = QueryList<T>(emitDistinctChangesOnly: emitDistinctChangesOnly);

  final void Function(List<Object?> out) _collect;

  /// The results, kept up to date by [refresh].
  final QueryList<T> list;

  /// Marks the results stale: an embedded view that may contain matches was
  /// created, inserted, moved or removed. Runs untracked: it may happen
  /// while a template is being refreshed (Angular inserts control-flow views
  /// with no active consumer).
  void setDirty() {
    if (list._dirty && list._onDirty == null) return;
    final prev = setActiveConsumer(null);
    try {
      list.setDirty();
    } finally {
      setActiveConsumer(prev);
    }
  }

  /// The current matches, freshly collected.
  List<Object?> collect() {
    final out = <Object?>[];
    _collect(out);
    return out;
  }

  /// Port of `ɵɵqueryRefresh`: recollects the results when they are stale
  /// and notifies [QueryList.changes]. Returns true when it refreshed.
  bool refresh() {
    if (!list._dirty) return false;
    list.reset(collect(), unwrapElementRef);
    list.notifyOnChanges();
    return true;
  }

  /// Completes the [QueryList.changes] stream.
  void destroy() => list.destroy();
}

/// Marks each query in [queries] dirty (called by containers when their
/// views change).
void setQueriesDirty(List<Query<Object?>> queries) {
  for (var i = 0; i < queries.length; i++) {
    queries[i].setDirty();
  }
}

// ---------------------------------------------------------------------------
// Query signals (viewChild / viewChildren / contentChild / contentChildren)
// ---------------------------------------------------------------------------

/// Error thrown when a required query (`viewChild.required`,
/// `contentChild.required`) is read and has no result (NG0951).
class RequiredQueryError extends StateError {
  RequiredQueryError() : super('NG0951: Child query result is required but no value is available.');
}

/// Shared implementation of the query signals (Angular's `QuerySignalNode`).
/// The signal is created by the authoring function in a field initializer and
/// bound to its [Query] by the generated view once the directive exists.
abstract base class _QuerySignal<R> implements Signal<R> {
  _QuerySignal(String? debugName) {
    _signal = computed<R>(() {
      _dirtyCounter();
      return _read();
    }, debugName: debugName);
  }

  late final Signal<R> _signal;
  final WritableSignal<int> _dirtyCounter = signal(0);
  Query<Object?>? _query;
  View? _view;

  void _bind(Query<Object?> query, View view) {
    _query = query;
    _view = view;
    query.list.onDirty(() => _dirtyCounter.update((v) => v + 1));
  }

  /// Fresh results, or null while unbound or while the declaring view is
  /// being created (Angular returns empty results in creation mode).
  QueryList<Object?>? _results() {
    final q = _query;
    final v = _view;
    if (q == null || v == null || v.creationMode) return null;
    q.list.reset(q.collect(), unwrapElementRef);
    return q.list;
  }

  R _read();

  @override
  R call() => _signal();

  @override
  String toString() => '[Query Signal]';
}

/// `viewChild()` / `contentChild()`: the first result, or null.
final class ChildQuerySignal<T> extends _QuerySignal<T?> {
  ChildQuerySignal(super.debugName);

  @override
  T? _read() {
    final list = _results();
    return list == null || list.isEmpty ? null : list.first as T;
  }
}

/// `viewChild.required()` / `contentChild.required()`: the first result;
/// throws [RequiredQueryError] when there is none.
final class RequiredChildQuerySignal<T> extends _QuerySignal<T> {
  RequiredChildQuerySignal(super.debugName);

  @override
  T _read() {
    final list = _results();
    if (list == null || list.isEmpty) throw RequiredQueryError();
    return list.first as T;
  }
}

/// `viewChildren()` / `contentChildren()`: all results (an unmodifiable
/// list, the same instance while the results do not change).
final class ChildrenQuerySignal<T> extends _QuerySignal<List<T>> {
  ChildrenQuerySignal(super.debugName);

  List<T>? _flatValue;

  @override
  List<T> _read() {
    final list = _results();
    if (list == null) return List<T>.unmodifiable(const []);
    final previous = _flatValue;
    if (previous == null || list.changesDetected) {
      return _flatValue = List<T>.unmodifiable(list.map((e) => e as T));
    }
    return previous;
  }
}

/// Binds the query signal [target] (created by `viewChild()` & co.) to
/// [query], declared by [view] (Angular's `bindQueryToSignal`).
void bindQuerySignal(Object? target, Query<Object?> query, View view) {
  if (target is! _QuerySignal<Object?>) {
    throw ArgumentError('Expected a query signal (viewChild/viewChildren/contentChild/contentChildren).');
  }
  target._bind(query, view);
}

/// Signature of `viewChild()`: `viewChild<T>(locator)` and
/// `viewChild.required<T>(locator)`.
final class ViewChildFunction {
  const ViewChildFunction();

  /// Queries the first element, directive or token matching [locator] (a
  /// template reference name, or a directive / component / token type) in
  /// the component's own template. [read] selects another token of the
  /// matched node (e.g. `ElementRef`, `ViewContainerRef`).
  Signal<T?> call<T>(Object locator, {Object? read, String? debugName}) => ChildQuerySignal<T>(debugName);

  /// Like [call], but reading the signal throws when nothing matches.
  Signal<T> required<T>(Object locator, {Object? read, String? debugName}) =>
      RequiredChildQuerySignal<T>(debugName);
}

/// Signature of `contentChild()`.
final class ContentChildFunction {
  const ContentChildFunction();

  /// Queries the first match of [locator] in the content of the directive's
  /// host element. With `descendants: false` only direct children match.
  Signal<T?> call<T>(Object locator, {bool descendants = true, Object? read, String? debugName}) =>
      ChildQuerySignal<T>(debugName);

  /// Like [call], but reading the signal throws when nothing matches.
  Signal<T> required<T>(Object locator, {bool descendants = true, Object? read, String? debugName}) =>
      RequiredChildQuerySignal<T>(debugName);
}

/// Initializes a view child query: a signal of the first match of
/// [ViewChildFunction.call]'s locator in the component's template.
const ViewChildFunction viewChild = ViewChildFunction();

/// Initializes a content child query (first match in the host's content).
const ContentChildFunction contentChild = ContentChildFunction();

/// Initializes a view children query: a signal of all matches of [locator]
/// in the component's template, in document order.
Signal<List<T>> viewChildren<T>(Object locator, {Object? read, String? debugName}) =>
    ChildrenQuerySignal<T>(debugName);

/// Initializes a content children query: a signal of all matches of
/// [locator] in the content of the host element. By default only direct
/// children match (`descendants: false`).
Signal<List<T>> contentChildren<T>(Object locator, {bool descendants = false, Object? read, String? debugName}) =>
    ChildrenQuerySignal<T>(debugName);

// ---------------------------------------------------------------------------
// Decorators
// ---------------------------------------------------------------------------

/// Configures a view query on a field or setter: it receives the first match
/// of [selector] (a template reference name, `'a, b'` for several, or a
/// directive / component / token type). Prefer [viewChild].
class ViewChild {
  const ViewChild(this.selector, {this.read, this.static = false});
  final Object selector;
  final Object? read;

  /// Resolve before change detection runs: only matches outside embedded
  /// views, available in `ngOnInit`.
  final bool static;
}

/// Configures a view query receiving a [QueryList] of all matches. Prefer
/// [viewChildren].
class ViewChildren {
  const ViewChildren(this.selector, {this.read, this.emitDistinctChangesOnly = true});
  final Object selector;
  final Object? read;
  final bool emitDistinctChangesOnly;
}

/// Configures a content query on a field or setter (first match in the
/// host's content). Prefer [contentChild].
class ContentChild {
  const ContentChild(this.selector, {this.read, this.descendants = true, this.static = false});
  final Object selector;
  final Object? read;
  final bool descendants;
  final bool static;
}

/// Configures a content query receiving a [QueryList] of all matches in the
/// host's content. Prefer [contentChildren].
class ContentChildren {
  const ContentChildren(this.selector,
      {this.read, this.descendants = false, this.emitDistinctChangesOnly = true});
  final Object selector;
  final Object? read;
  final bool descendants;
  final bool emitDistinctChangesOnly;
}
