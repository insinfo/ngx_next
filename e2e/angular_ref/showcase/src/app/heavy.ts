import { Component } from '@angular/core';

@Component({
  selector: 'app-heavy',
  template: '<div class="heavy">Heavy component loaded ({{ rows.length }} rows) @for (r of rows; track r) {<span class="cell">{{ r }}</span>}</div>',
  styles: ['.heavy { display: flex; flex-wrap: wrap; gap: 4px; } .cell { padding: 0 4px; background: #e0e7ff; border-radius: 3px; }'],
})
export class Heavy {
  readonly rows = Array.from({ length: 12 }, (_, i) => `r${i + 1}`);
}
