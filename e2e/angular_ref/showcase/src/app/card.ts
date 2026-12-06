import { ChangeDetectionStrategy, Component } from '@angular/core';

@Component({
  selector: 'app-card',
  changeDetection: ChangeDetectionStrategy.OnPush,
  styleUrl: '../../lib/card.scss',
  template: `
<header><ng-content select="[card-title]"></ng-content></header>
<div class="body"><ng-content></ng-content></div>
<footer><ng-content select="app-card-footer, [card-footer]">No footer.</ng-content></footer>
`,
})
export class Card {}

@Component({ selector: 'app-card-footer', template: '<small>footer: <ng-content></ng-content></small>' })
export class CardFooter {}
