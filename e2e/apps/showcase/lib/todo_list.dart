import 'package:ngx_next/core.dart';

import 'highlight.dart';

class Todo {
  const Todo(this.id, this.text, {this.done = false});
  final int id;
  final String text;
  final bool done;
  Todo toggled() => Todo(id, text, done: !done);
}

/// @for with track/$index/$first/$last/$even/@empty, @if/@else, @switch,
/// @let, signals and computed.
@Component(
  selector: 'app-todo-list',
  imports: [Highlight],
  styleUrl: 'todo_list.scss',
  template: '''
<h2>Todos</h2>
<div class="add">
  <input type="text" id="new-todo" placeholder="What needs to be done?" #box
         (keyup.enter)="add(box.value); box.value = ''">
  <button id="add-todo" (click)="add(box.value); box.value = ''">Add</button>
</div>
<div class="filters">
  @for (f of filters; track f) {
    <button class="filter" [class.active]="filter() === f" (click)="filter.set(f)">{{ f }}</button>
  }
</div>
@let shown = visible();
<ul class="todos">
  @for (todo of shown; track todo.id; let i = \$index, first = \$first, last = \$last, even = \$even) {
    <li [appHighlight]="todo.text" [class.done]="todo.done" [class.first]="first" [class.last]="last" [class.even]="even">
      <input type="checkbox" class="toggle" [checked]="todo.done" (change)="toggle(todo)">
      <span class="text">{{ i + 1 }}. {{ todo.text }}</span>
      <button class="remove" (click)="remove(todo); \$event.stopPropagation()">x</button>
    </li>
  } @empty {
    <li class="empty">Nothing here.</li>
  }
</ul>
<p class="summary">
  @if (remaining() === 0) {
    <b>All done!</b>
  } @else if (remaining() === 1) {
    <b>1 item left</b>
  } @else {
    <b>{{ remaining() }} items left</b>
  }
  ·
  @switch (filter()) {
    @case ('active') { <i>showing active</i> }
    @case ('done') { <i>showing done</i> }
    @default { <i>showing all</i> }
  }
</p>
''',
)
class TodoList {
  final filters = const ['all', 'active', 'done'];
  int _nextId = 4;
  final todos = signal(const [Todo(1, 'Write the template'), Todo(2, 'Run ngx build', done: true), Todo(3, 'Ship it')]);
  final filter = signal('all');
  late final remaining = computed(() => todos().where((t) => !t.done).length);
  late final visible = computed(() => switch (filter()) {
        'active' => todos().where((t) => !t.done).toList(),
        'done' => todos().where((t) => t.done).toList(),
        _ => todos(),
      });

  void add(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    todos.update((l) => [...l, Todo(_nextId++, t)]);
  }

  void toggle(Todo t) => todos.update((l) => [for (final x in l) x.id == t.id ? x.toggled() : x]);

  void remove(Todo t) => todos.update((l) => [for (final x in l) if (x.id != t.id) x]);
}
