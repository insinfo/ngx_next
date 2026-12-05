// Profiler tab (port of ng-devtools' profiler: recording, frame bar chart
// and per-frame directive breakdown).
import 'package:ngx_next/core.dart';

import 'devtools_client.dart';

@Component(
  selector: 'ngx-profiler-tab',
  template: '''
<div class="toolbar">
  @if (client.recording()) {
    <button class="rec" (click)="client.stopProfiling()">Stop recording</button>
    <span>Recording… interact with the application.</span>
  } @else {
    <button (click)="client.startProfiling()">Start recording</button>
  }
  <span class="muted">{{ client.profilerFrames().length }} change detection cycles</span>
</div>
<div class="frames">
  @for (f of client.profilerFrames(); track \$index; let i = \$index) {
    <div class="frame-bar" [class.selected]="client.selectedFrameIndex() == i"
         [style.height.%]="barHeight(f.duration)"
         [title]="frameTitle(i)" (click)="client.selectedFrameIndex.set(i)"></div>
  } @empty {
    <p class="empty">No frames recorded.</p>
  }
</div>
@if (client.selectedFrameIndex() != null) {
  <h4>{{ frameTitle(client.selectedFrameIndex()!) }}</h4>
  <table class="profile">
    <tr><th>Directive</th><th>Total (ms)</th><th>Change detection</th><th>Lifecycle / outputs</th></tr>
    @for (r of client.profileRows(); track \$index) {
      <tr>
        <td [style.padding-left.px]="4 + r.depth * 12" [class.component]="r.isComponent">{{ r.name }}</td>
        <td><span class="bar" [style.width.px]="barWidth(r.total)"></span> {{ ms(r.total) }}</td>
        <td>{{ ms(r.changeDetection) }}</td>
        <td class="muted">{{ details(r) }}</td>
      </tr>
    }
  </table>
}
''',
)
class ProfilerTab {
  final DevToolsClient client = inject<DevToolsClient>(DevToolsClient);

  num barHeight(num duration) {
    final max = client.maxFrameDuration();
    if (max <= 0) return 4;
    final h = duration / max * 100;
    return h < 4 ? 4 : h;
  }

  num barWidth(num total) {
    num max = 0;
    for (final r in client.profileRows()) {
      if (r.total > max) max = r.total;
    }
    return max <= 0 ? 0 : total / max * 120;
  }

  String ms(num v) => v.toStringAsFixed(2);

  String frameTitle(int i) {
    final frames = client.profilerFrames();
    if (i >= frames.length) return '';
    final f = frames[i];
    final source = f.source.isEmpty ? '' : ' (${f.source})';
    return 'Cycle #${i + 1}: ${ms(f.duration)} ms$source';
  }

  String details(ProfileRow r) => [
        for (final e in r.lifecycle.entries) '${e.key} ${ms(e.value)}',
        for (final e in r.outputs.entries) '(${e.key}) ${ms(e.value)}',
      ].join(', ');
}
