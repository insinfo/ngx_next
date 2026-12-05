import 'package:ngx_next/core.dart';

import 'widgets.dart';

class User {
  User(this.name);
  final String name;
}

@Component(
  selector: 'app-root',
  imports: [Card, Counter, Highlight, Unless, WithGreeting, Greet, ShoutPipe],
  styles: ['h1 { color: red; }'],
  template: '''
<div class="unsafe" [innerHTML]="html"></div><a class="link" [href]="link">l</a>
<h1 [title]="title" [class.big]="big()" [style.width.px]="width">{{ title | shout }}</h1>
@let total = items().length;
<p [highlight]="true">Total {{ total }}</p>
@if (user(); as u) {<span id="user">{{ u.name }}</span>} @else {<span>anon</span>}
<ul>
  @for (item of items(); track item; let i = \$index, last = \$last) {
    <li [attr.data-last]="last ? 'yes' : null">{{ i }}:{{ item }}</li>
  } @empty {<li>none</li>}
</ul>
@switch (mode()) { @case ('a') {<b>A</b>} @case ('b') {<b>B</b>} @default {<b>?</b>} }
<x-card><h2 card-title>Card title</h2><p>body {{ title }}</p></x-card>
<x-counter #ctr label="Clicks" [(count)]="clicks" (changed)="onChanged(\$event)" note="n1"></x-counter>
<input #box [value]="title"><em>{{ box.value }}</em><i>{{ ctr.note }}</i>
<ng-template [xUnless]="hidden()" let-v><i>{{ v }}</i></ng-template>
<div *xUnless="hidden()">star</div>
<ng-template withGreeting><x-greet></x-greet></ng-template>
''',
)
class App {
  String title = 'Hello';
  String html = '<b>ok</b><img src=x onerror=alert(1)><script>bad()</script>';
  String link = 'javascript:alert(1)';
  final big = signal(true);
  int? width = 10;
  final user = signal<User?>(User('Ann'));
  final items = signal(<String>['a', 'b']);
  final mode = signal('a');
  final clicks = signal(1);
  final hidden = signal(false);
  final events = <int>[];

  void onChanged(int v) => events.add(v);
}
