import 'package:ngx_next/core.dart';

/// Root component: emulated, with styles from every source (styleUrls,
/// template `<link>`, inline styles and a template `<style>`).
@Component(
  selector: 'app-root',
  template: '''
<link rel="stylesheet" href="tpl.css">
<style>h1 { font-weight: bold; }</style>
<h1>Styles</h1>
<p [style.--size]="size()">sized</p>
<shadow-card><b>projected</b></shadow-card>
@if (showNote()) {
  <plain-note></plain-note>
}
<iso-box></iso-box>
<no-style></no-style>
''',
  styles: [':host { display: block; --accent: blue; } h1 { color: var(--accent); } em { color: var(--global--ink); }'],
  styleUrls: ['app.css'],
  imports: [ShadowCard, PlainNote, IsoBox, NoStyle],
)
class AppRoot {
  final size = signal('2px');
  final showNote = signal(true);
}

/// Shadow DOM, with content projection (no slots).
@Component(
  selector: 'shadow-card',
  template: '<div class="c"><ng-content></ng-content></div>',
  styles: ['.c { color: green; }'],
  encapsulation: ViewEncapsulation.shadowDom,
)
class ShadowCard {}

@Component(
  selector: 'plain-note',
  template: '<span class="note">note</span>',
  styles: ['.note { margin: 0; }'],
  encapsulation: ViewEncapsulation.none,
)
class PlainNote {}

@Component(
  selector: 'iso-box',
  template: '<i>iso</i>',
  styles: ['i { color: red; }'],
  encapsulation: ViewEncapsulation.experimentalIsolatedShadowDom,
)
class IsoBox {}

/// Emulated without styles: compiled without encapsulation.
@Component(selector: 'no-style', template: '<u>u</u>')
class NoStyle {}
