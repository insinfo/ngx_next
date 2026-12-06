import 'package:ngx_next/core.dart';

import 'lazy_panel.dart' show LazyPanel;

/// `@defer` with timer and `when` triggers and prefetching, and an error
/// boundary.
@Component(
  selector: 'app-blocks',
  imports: [LazyPanel],
  template: '''
<h2>Blocks</h2>
<div id="timer">
  @defer (on timer(1500ms)) {
    <p id="timer-content">loaded after a timer</p>
  } @placeholder (minimum 100ms) {
    <p>waiting for the timer</p>
  }
</div>
<div id="when">
  @defer (when ready(); prefetch on idle) {
    <app-lazy-panel id="lazy"></app-lazy-panel>
  } @placeholder {
    <p>not ready</p>
  }
  <button id="ready" (click)="ready.set(true)">ready</button>
</div>
<div id="boundary">
  @boundary {
    <p id="risky">{{ risky() }}</p>
  } @error (let e) {
    <p id="caught">caught: {{ e }}</p>
  }
  <button id="break" (click)="broken.set(true)">break</button>
</div>
''',
)
class BlocksDemo {
  final ready = signal(false);
  final broken = signal(false);

  String risky() {
    if (broken()) throw StateError('the component broke');
    return 'all good';
  }
}
