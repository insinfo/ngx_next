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

/// The `ngOnDestroy` calls of the destroy order specs.
final List<String> destroyed = [];

@Component(selector: 'destroy-child', template: '')
class DestroyChild implements OnDestroy {
  final name = input('');

  @override
  void ngOnDestroy() => destroyed.add(name());
}

@Component(
  selector: 'destroy-parent',
  imports: [DestroyChild],
  template: r'<ng-content /><destroy-child [name]="`child of ${name()}`" />',
)
class DestroyParent implements OnDestroy {
  final name = input('');

  @override
  void ngOnDestroy() => destroyed.add(name());
}

@Directive(selector: '[destroyDir]')
class DestroyDir implements OnDestroy {
  final name = input('', alias: 'destroyDir');

  @override
  void ngOnDestroy() => destroyed.add(name());
}

/// No hooks of its own: only its view has some.
@Component(
  selector: 'destroy-plain',
  imports: [DestroyChild],
  template: '<ng-content /><destroy-child name="child of plain" />',
)
class DestroyPlain {}

class DestroyService implements OnDestroy {
  @override
  void ngOnDestroy() => destroyed.add('service');
}

class OtherDestroyService implements OnDestroy {
  @override
  void ngOnDestroy() => destroyed.add('other service');
}

/// Creates its services in the reverse order of their declaration.
@Directive(
  selector: '[destroyServices]',
  providers: [
    ClassProvider(DestroyService, DestroyService.new),
    ClassProvider(OtherDestroyService, OtherDestroyService.new),
  ],
)
class DestroyServices implements OnDestroy {
  final other = inject<OtherDestroyService>(OtherDestroyService);
  final service = inject<DestroyService>(DestroyService);

  @override
  void ngOnDestroy() => destroyed.add('services directive');
}

@Component(
  selector: 'destroy-provider',
  providers: [ClassProvider(DestroyService, DestroyService.new)],
  template: '<ng-content />',
)
class DestroyProvider implements OnDestroy {
  final service = inject<DestroyService>(DestroyService);

  @override
  void ngOnDestroy() => destroyed.add('provider component');
}

@Component(
  selector: 'destroy-order',
  imports: [DestroyChild, DestroyDir, DestroyParent, DestroyPlain, DestroyProvider, DestroyServices],
  template: '''
@if (show() == 1) {
  <div>
    <destroy-parent name="parent1" /><destroy-parent name="parent2" />
  </div>
}
@if (show() == 2) {
  <destroy-parent name="parent1"><destroy-child name="projected1" /></destroy-parent>
  <destroy-parent name="parent2"><destroy-child name="projected2" /></destroy-parent>
}
@if (show() == 3) {
  <p destroyDir="outer"><i destroyDir="inner"></i><destroy-child name="both" destroyDir="directive" /></p>
  <destroy-plain><b destroyDir="projected"></b></destroy-plain>
  <ng-container destroyDir="container"><u destroyDir="inside"></u></ng-container>
}
@if (show() == 4) {
  <destroy-parent name="first" />
  @if (true) { <destroy-child name="in block" /> }
  <destroy-parent name="last" />
}
@if (show() == 5) {
  <destroy-provider><b destroyDir="content"></b></destroy-provider>
  <p destroyServices><i destroyDir="inner"></i></p>
}
''',
)
class DestroyOrder {
  final show = signal(1);
}
