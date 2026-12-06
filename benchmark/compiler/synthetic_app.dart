// Generates synthetic applications for the compiler benchmarks: N
// components (one per file, grouped in feature folders) forming a tree in
// which component i renders components 3i+1..3i+3, with templates that use
// control flow (@if/@else, @for/@empty, @switch, @defer, @let), property,
// attribute, class and event bindings, two-way-free signal state, pipes
// with arguments, a shared attribute directive with host bindings, inputs,
// outputs and view queries.
//
// The same app is emitted as an ngx_next package (Dart) and as an Angular
// project (TypeScript, for benchmark/compiler/ngc_bench.dart): the
// templates only differ in the expression syntax of the two languages.
import 'dart:convert';
import 'dart:io';

/// How the synthetic components are styled (see [writeDartApp]).
enum StyleFlavor { inline, css, scss }

/// Children of component [i] in an app of [count] components.
List<int> childrenOf(int i, int count) => [
      for (var c = 3 * i + 1; c <= 3 * i + 3; c++)
        if (c < count) c,
    ];

/// Components per feature folder.
const int componentsPerFeature = 50;

String _id(int i) => i.toString().padLeft(4, '0');

String featureOf(int i) => 'feature_${_id(i ~/ componentsPerFeature)}';

/// Template of component [i]; [ts] selects TypeScript expression syntax.
String templateOf(int i, int count, {required bool ts}) {
  final eq = ts ? '===' : '==';
  final b = StringBuffer()
    ..writeln('<section class="card" [class.active]="active()" [attr.aria-label]="title()" [tooltip]="title()">')
    ..writeln('  <header>')
    ..writeln('    <h2 [title]="title()">{{ title() | truncate:24 }}</h2>')
    ..writeln('    @if (loading()) {')
    ..writeln('      <span class="spinner">Loading</span>')
    ..writeln('    } @else {')
    ..writeln('      <span class="count">{{ items().length }} items, {{ total() | money:\'EUR\' }}</span>')
    ..writeln('    }')
    ..writeln('  </header>')
    ..writeln('  <input #box [value]="query()" (keyup.enter)="search(box.value)" placeholder="Search">')
    ..writeln('  <ul #list>')
    ..writeln('    @for (item of filtered(); track item.id; let i = \$index, last = \$last) {')
    ..writeln('      <li [class.last]="last" [class.selected]="item.id $eq selectedId()" (click)="select(item)" '
        '[tooltip]="item.name">')
    ..writeln('        {{ i + 1 }}. {{ item.name | shout }} - {{ item.price | money:\'USD\' }}')
    ..writeln('        @if (item.id $eq selectedId()) { <strong>selected</strong> }')
    ..writeln('      </li>')
    ..writeln('    } @empty {')
    ..writeln('      <li class="empty">No items</li>')
    ..writeln('    }')
    ..writeln('  </ul>')
    ..writeln('  @switch (mode()) {')
    ..writeln('    @case (\'grid\') { <div class="grid" [style.width.px]="width()">grid</div> }')
    ..writeln('    @case (\'list\') { <div class="list">list</div> }')
    ..writeln('    @default { <div class="other">{{ mode() }}</div> }')
    ..writeln('  }')
    ..writeln('  @let doubled = items().length * 2;')
    ..writeln('  <footer>')
    ..writeln('    <span>{{ doubled }}</span>')
    ..writeln('    <button type="button" (click)="toggle()" [disabled]="loading()">Toggle</button>')
    ..writeln('  </footer>');
  final children = childrenOf(i, count);
  for (var k = 0; k < children.length; k++) {
    final c = children[k];
    final child = '<app-cmp-$c [title]="title() + \'/$k\'" (picked)="select(\$event)"></app-cmp-$c>';
    // Every fifth component defers its last child.
    if (i % 5 == 0 && k == children.length - 1) {
      b
        ..writeln('  @defer (on idle) {')
        ..writeln('    $child')
        ..writeln('  } @placeholder {')
        ..writeln('    <p class="placeholder">...</p>')
        ..writeln('  }');
    } else {
      b.writeln('  $child');
    }
  }
  b.writeln('</section>');
  return b.toString();
}

/// Writes the ngx_next (Dart) app of [count] components to [dir], with a
/// package config resolving `ngx_next` from [ngxRoot]. Returns the source
/// files written (excluding the package config).
///
/// [styles] selects how each component is styled: inline CSS `styles`
/// (default), a `.css` styleUrl, or a `.scss` styleUrl using a shared
/// partial (`lib/shared/_theme.scss`) with variables and a mixin (the same
/// CSS once compiled).
List<File> writeDartApp(Directory dir, int count, Directory ngxRoot, {StyleFlavor styles = StyleFlavor.inline}) {
  final files = <File>[];
  void write(String rel, String content) {
    final f = File('${dir.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    files.add(f);
  }

  write('pubspec.yaml', '''
name: synthetic_app
publish_to: none
environment:
  sdk: '>=3.6.2 <4.0.0'
dependencies:
  ngx_next:
    path: ${ngxRoot.path}
''');
  write('lib/shared/models.dart', '''
class Item {
  const Item(this.id, this.name, this.price);
  final int id;
  final String name;
  final double price;
}

List<Item> sampleItems(int seed) => [
      for (var i = 0; i < 5; i++) Item(seed * 10 + i, 'item \${seed * 10 + i}', (seed + i) * 1.5),
    ];
''');
  write('lib/shared/pipes.dart', '''
import 'package:ngx_next/core.dart';

@Pipe('truncate')
class TruncatePipe {
  String transform(String value, [int length = 10]) =>
      value.length <= length ? value : '\${value.substring(0, length)}...';
}

@Pipe('money')
class MoneyPipe {
  String transform(num value, [String currency = 'USD']) => '\$currency \${value.toStringAsFixed(2)}';
}

@Pipe('shout')
class ShoutPipe {
  String transform(String value) => value.toUpperCase();
}
''');
  write('lib/shared/tooltip.dart', '''
import 'package:ngx_next/core.dart';

@Directive(selector: '[tooltip]', host: {'[attr.data-tooltip]': 'tooltip()', '(mouseenter)': 'show()', '(mouseleave)': 'hide()'})
class TooltipDirective {
  final tooltip = input('');
  bool visible = false;
  void show() => visible = true;
  void hide() => visible = false;
}
''');
  if (styles == StyleFlavor.scss) {
    write('lib/shared/_theme.scss', r'''
$gap: 4px !default;
$border: #ccc;
$accent: #c00;

@mixin card($pad: $gap) {
  padding: $pad;
  border: 1px solid $border;
}
''');
  }
  for (var i = 0; i < count; i++) {
    final children = childrenOf(i, count);
    final imports = StringBuffer()
      ..writeln("import 'package:ngx_next/core.dart';")
      ..writeln()
      ..writeln("import '../shared/models.dart';")
      ..writeln("import '../shared/pipes.dart';")
      ..writeln("import '../shared/tooltip.dart';");
    for (final c in children) {
      final path = featureOf(c) == featureOf(i) ? 'cmp_${_id(c)}.dart' : '../${featureOf(c)}/cmp_${_id(c)}.dart';
      imports.writeln("import '$path';");
    }
    final template = templateOf(i, count, ts: false).replaceAll(r'$', r'\$');
    write('lib/${featureOf(i)}/cmp_${_id(i)}.dart', '''
$imports
@Component(
  selector: 'app-cmp-$i',
  imports: [${[for (final c in children) 'Cmp$c', 'TruncatePipe', 'MoneyPipe', 'ShoutPipe', 'TooltipDirective'].join(', ')}],
  template: \'\'\'
$template\'\'\',
  ${switch (styles) {
      StyleFlavor.inline => "styles: ['.card { padding: 4px; border: 1px solid #ccc; } .active { color: #c00; } .selected { font-weight: bold; }'],",
      StyleFlavor.css => "styleUrl: 'cmp_${_id(i)}.css',",
      StyleFlavor.scss => "styleUrl: 'cmp_${_id(i)}.scss',",
    }}
)
class Cmp$i {
  final title = input('Component $i');
  final picked = output<Item>();
  final items = signal<List<Item>>(sampleItems($i));
  final query = signal('');
  final loading = signal(false);
  final selectedId = signal(-1);
  final mode = signal('${const ['grid', 'list', 'other'][i % 3]}');
  final active = signal(false);
  final width = signal(${100 + i % 50});
  late final filtered = computed(() => [
        for (final item in items())
          if (item.name.contains(query())) item,
      ]);
  late final total = computed(() => items().fold<double>(0, (sum, item) => sum + item.price));
  final list = viewChild<ElementRef<Object>>('list');

  void select(Item item) {
    selectedId.set(item.id);
    picked.emit(item);
  }

  void search(String value) => query.set(value);

  void toggle() => active.update((value) => !value);
}
''');
    switch (styles) {
      case StyleFlavor.inline:
        break;
      case StyleFlavor.css:
        write('lib/${featureOf(i)}/cmp_${_id(i)}.css',
            '.card {\n  padding: 4px;\n  border: 1px solid #ccc;\n}\n\n.active {\n  color: #c00;\n}\n\n'
            '.selected {\n  font-weight: bold;\n}\n');
      case StyleFlavor.scss:
        write('lib/${featureOf(i)}/cmp_${_id(i)}.scss', '''
@use '../shared/theme';

.card {
  @include theme.card;
}

.active {
  color: theme.\$accent;
}

.selected {
  font-weight: bold;
}
''');
    }
  }
  write('lib/app.dart', '''
import 'package:ngx_next/core.dart';

import '${featureOf(0)}/cmp_0000.dart';

@Component(selector: 'app-root', imports: [Cmp0], template: '<app-cmp-0 title="Synthetic app"></app-cmp-0>')
class AppComponent {}
''');
  write('web/main.dart', '''
import 'package:ngx_next/browser.dart';
import 'package:synthetic_app/app.ngx.dart';

Future<void> main() async {
  await bootstrapApplication(AppComponentNgDef);
}
''');
  _writePackageConfig(dir, ngxRoot);
  return files;
}

/// Writes `.dart_tool/package_config.json` resolving `ngx_next` (and its
/// dependencies) like [ngxRoot]'s own package config does, without running
/// `pub get`.
void _writePackageConfig(Directory dir, Directory ngxRoot) {
  final own = jsonDecode(File('${ngxRoot.path}/.dart_tool/package_config.json').readAsStringSync())
      as Map<String, Object?>;
  final configDir = Uri.directory('${ngxRoot.path}/.dart_tool/');
  final packages = <Map<String, Object?>>[
    for (final p in (own['packages']! as List<Object?>).cast<Map<String, Object?>>())
      {...p, 'rootUri': configDir.resolve(p['rootUri']! as String).toString()},
    {'name': 'synthetic_app', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'},
  ];
  File('${dir.path}/.dart_tool/package_config.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert({'configVersion': 2, 'packages': packages}));
}

/// Path of the Dart file of component [i] in an app written to [dir].
String dartComponentPath(Directory dir, int i) => '${dir.path}/lib/${featureOf(i)}/cmp_${_id(i)}.dart';

/// Writes the equivalent Angular (TypeScript) project of [count] components
/// to [dir] (package.json pinned to [angularVersion], tsconfig.json with
/// `strictTemplates`).
void writeAngularApp(Directory dir, int count, {String angularVersion = '22'}) {
  void write(String rel, String content) => File('${dir.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  write('package.json', const JsonEncoder.withIndent('  ').convert({
    'name': 'synthetic-app',
    'private': true,
    'dependencies': {
      '@angular/core': '^$angularVersion.0.0',
      '@angular/common': '^$angularVersion.0.0',
      '@angular/compiler': '^$angularVersion.0.0',
      '@angular/platform-browser': '^$angularVersion.0.0',
      'rxjs': '^7.8.0',
      'tslib': '^2.6.0',
    },
    'devDependencies': {
      '@angular/compiler-cli': '^$angularVersion.0.0',
      'typescript': '*',
    },
  }));
  write('tsconfig.json', const JsonEncoder.withIndent('  ').convert({
    'compilerOptions': {
      'outDir': './out-tsc',
      // TypeScript 6 requires it when outDir is set (TS5011).
      'rootDir': './src',
      'strict': true,
      'target': 'ES2022',
      'module': 'ES2022',
      'moduleResolution': 'bundler',
      'lib': ['ES2022', 'dom'],
      'skipLibCheck': true,
      'incremental': true,
      'tsBuildInfoFile': './out-tsc/.tsbuildinfo',
    },
    'angularCompilerOptions': {'strictTemplates': true, 'strictInjectionParameters': true},
    'include': ['src/**/*.ts'],
  }));
  write('src/app/shared/models.ts', '''
export interface Item { id: number; name: string; price: number; }

export function sampleItems(seed: number): Item[] {
  return Array.from({length: 5}, (_, i) => ({id: seed * 10 + i, name: `item \${seed * 10 + i}`, price: (seed + i) * 1.5}));
}
''');
  write('src/app/shared/pipes.ts', '''
import {Pipe, PipeTransform} from '@angular/core';

@Pipe({name: 'truncate'})
export class TruncatePipe implements PipeTransform {
  transform(value: string, length = 10): string { return value.length <= length ? value : `\${value.substring(0, length)}...`; }
}

@Pipe({name: 'money'})
export class MoneyPipe implements PipeTransform {
  transform(value: number, currency = 'USD'): string { return `\${currency} \${value.toFixed(2)}`; }
}

@Pipe({name: 'shout'})
export class ShoutPipe implements PipeTransform {
  transform(value: string): string { return value.toUpperCase(); }
}
''');
  write('src/app/shared/tooltip.ts', '''
import {Directive, input} from '@angular/core';

@Directive({selector: '[tooltip]', host: {'[attr.data-tooltip]': 'tooltip()', '(mouseenter)': 'show()', '(mouseleave)': 'hide()'}})
export class TooltipDirective {
  readonly tooltip = input('');
  visible = false;
  show() { this.visible = true; }
  hide() { this.visible = false; }
}
''');
  for (var i = 0; i < count; i++) {
    final children = childrenOf(i, count);
    final imports = StringBuffer()
      ..writeln("import {Component, ElementRef, computed, input, output, signal, viewChild} from '@angular/core';")
      ..writeln("import {Item, sampleItems} from '../shared/models';")
      ..writeln("import {MoneyPipe, ShoutPipe, TruncatePipe} from '../shared/pipes';")
      ..writeln("import {TooltipDirective} from '../shared/tooltip';");
    for (final c in children) {
      final path = featureOf(c) == featureOf(i) ? './cmp_${_id(c)}' : '../${featureOf(c)}/cmp_${_id(c)}';
      imports.writeln("import {Cmp$c} from '$path';");
    }
    final template = templateOf(i, count, ts: true).replaceAll('`', r'\`').replaceAll(r'${', r'\${');
    write('src/app/${featureOf(i)}/cmp_${_id(i)}.ts', '''
$imports
@Component({
  selector: 'app-cmp-$i',
  imports: [${[for (final c in children) 'Cmp$c', 'TruncatePipe', 'MoneyPipe', 'ShoutPipe', 'TooltipDirective'].join(', ')}],
  template: `
$template`,
  styles: ['.card { padding: 4px; border: 1px solid #ccc; } .active { color: #c00; } .selected { font-weight: bold; }'],
})
export class Cmp$i {
  readonly title = input('Component $i');
  readonly picked = output<Item>();
  readonly items = signal<Item[]>(sampleItems($i));
  readonly query = signal('');
  readonly loading = signal(false);
  readonly selectedId = signal(-1);
  readonly mode = signal('${const ['grid', 'list', 'other'][i % 3]}');
  readonly active = signal(false);
  readonly width = signal(${100 + i % 50});
  readonly filtered = computed(() => this.items().filter((item) => item.name.includes(this.query())));
  readonly total = computed(() => this.items().reduce((sum, item) => sum + item.price, 0));
  readonly list = viewChild<ElementRef<HTMLElement>>('list');

  select(item: Item) {
    this.selectedId.set(item.id);
    this.picked.emit(item);
  }

  search(value: string) { this.query.set(value); }

  toggle() { this.active.update((value) => !value); }
}
''');
  }
  write('src/main.ts', '''
import {Component} from '@angular/core';
import {bootstrapApplication} from '@angular/platform-browser';
import {Cmp0} from './app/${featureOf(0)}/cmp_0000';

@Component({selector: 'app-root', imports: [Cmp0], template: '<app-cmp-0 title="Synthetic app"></app-cmp-0>'})
export class AppComponent {}

bootstrapApplication(AppComponent);
''');
}

/// Path of the TypeScript file of component [i] in an app written to [dir].
String tsComponentPath(Directory dir, int i) => '${dir.path}/src/app/${featureOf(i)}/cmp_${_id(i)}.ts';
