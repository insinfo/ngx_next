import { Directive, computed, input, signal } from '@angular/core';

@Directive({
  selector: '[appHighlight]',
  host: {
    'class': 'hl',
    '[class.hl-on]': 'on()',
    '[style.border-left-color]': 'color()',
    '[attr.data-hl]': 'appHighlight()',
    '(click)': 'toggle()',
  },
})
export class Highlight {
  readonly appHighlight = input<string>('');
  readonly on = signal(false);
  readonly color = computed(() => (this.on() ? '#e91e63' : '#c7d2fe'));

  toggle() {
    this.on.update((v) => !v);
  }
}
