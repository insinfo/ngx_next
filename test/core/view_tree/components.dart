// Components of the view tree specs. Compiled by `dart run bin/ngx.dart
// build` into components.ngx.dart.
import 'package:ngx_next/core.dart';

/// Blocks at the root of other blocks' views.
@Component(
  selector: 'nested-blocks',
  template: '''
<div id="if">@if (outer()) {A @if (inner()) {<b>B</b>} @for (i of items(); track i) {<i>{{ i }}</i>}}</div>
<div id="switch">@switch (outer()) { @case (true) { @if (inner()) {<b>S</b>} } }</div>
''',
)
class NestedBlocks {
  final outer = signal(true);
  final inner = signal(true);
  final items = signal(<int>[1, 2]);
}

@Component(selector: 'leaf-cmp', template: '<u>leaf</u>')
class Leaf {}

/// A `ViewContainerRef` at the root of an `@if` view.
@Component(
  selector: 'root-vcr',
  template: '<div id="vcr">@if (show()) {<ng-container #vc></ng-container><p>after</p>}</div>',
)
class RootVcr {
  final show = signal(true);

  @ViewChild('vc', read: ViewContainerRef)
  ViewContainerRef? vc;
}
