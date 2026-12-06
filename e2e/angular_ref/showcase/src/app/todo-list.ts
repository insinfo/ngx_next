import { Component, computed, signal } from '@angular/core';
import { Highlight } from './highlight';

interface Todo {
  readonly id: number;
  readonly text: string;
  readonly done: boolean;
}

@Component({
  selector: 'app-todo-list',
  imports: [Highlight],
  styleUrl: '../../lib/todo_list.scss',
  template: `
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
  @for (todo of shown; track todo.id; let i = $index, first = $first, last = $last, even = $even) {
    <li [appHighlight]="todo.text" [class.done]="todo.done" [class.first]="first" [class.last]="last" [class.even]="even">
      <input type="checkbox" class="toggle" [checked]="todo.done" (change)="toggle(todo)">
      <span class="text">{{ i + 1 }}. {{ todo.text }}</span>
      <button class="remove" (click)="remove(todo); $event.stopPropagation()">x</button>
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
`,
})
export class TodoList {
  readonly filters = ['all', 'active', 'done'];
  private nextId = 4;
  readonly todos = signal<readonly Todo[]>([
    { id: 1, text: 'Write the template', done: false },
    { id: 2, text: 'Run ngx build', done: true },
    { id: 3, text: 'Ship it', done: false },
  ]);
  readonly filter = signal('all');
  readonly remaining = computed(() => this.todos().filter((t) => !t.done).length);
  readonly visible = computed(() => {
    switch (this.filter()) {
      case 'active':
        return this.todos().filter((t) => !t.done);
      case 'done':
        return this.todos().filter((t) => t.done);
      default:
        return this.todos();
    }
  });

  add(text: string) {
    const t = text.trim();
    if (!t) return;
    this.todos.update((l) => [...l, { id: this.nextId++, text: t, done: false }]);
  }

  toggle(t: Todo) {
    this.todos.update((l) => l.map((x) => (x.id === t.id ? { ...x, done: !x.done } : x)));
  }

  remove(t: Todo) {
    this.todos.update((l) => l.filter((x) => x.id !== t.id));
  }
}
