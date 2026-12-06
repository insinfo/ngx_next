// Runs processes for the AngularDart comparison and measures the peak RSS of
// the whole process tree.
//
// `dart run build_runner` is not a single process: the frontend server that
// compiles the build script is a child process, and other tools may spawn
// more. `/usr/bin/time -l` (macOS) only reports the peak RSS of the process
// it waits for. [TreeRssSampler] therefore polls `ps` and sums the resident
// set sizes of the root process and all its descendants; the reported peak
// is the larger of the sampled tree peak and the root's own exact peak
// (from `/usr/bin/time`, when available).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Polls `ps` every [interval] and records the largest total RSS of
/// [rootPid] and its descendants.
class TreeRssSampler {
  TreeRssSampler(this.rootPid, {this.interval = const Duration(milliseconds: 100)});

  final int rootPid;
  final Duration interval;

  /// Largest sampled total RSS of the tree, in bytes.
  int peakBytes = 0;

  /// Largest number of processes seen in the tree at once.
  int peakProcesses = 0;

  bool _running = false;
  Future<void>? _loop;

  /// Whether sampling is supported on this platform.
  static bool get supported => !Platform.isWindows;

  void start() {
    if (!supported || _running) return;
    _running = true;
    _loop = _run();
  }

  Future<void> stop() async {
    _running = false;
    await _loop;
  }

  Future<void> _run() async {
    while (_running) {
      await sample();
      await Future<void>.delayed(interval);
    }
  }

  /// Takes one sample now.
  Future<void> sample() async {
    final ProcessResult r;
    try {
      r = await Process.run('ps', ['-A', '-o', 'pid=,ppid=,rss=']);
    } on ProcessException {
      return;
    }
    if (r.exitCode != 0) return;
    final children = <int, List<int>>{};
    final rss = <int, int>{};
    for (final line in LineSplitter.split(r.stdout as String)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 3) continue;
      final pid = int.tryParse(parts[0]);
      final ppid = int.tryParse(parts[1]);
      final kb = int.tryParse(parts[2]);
      if (pid == null || ppid == null || kb == null) continue;
      rss[pid] = kb * 1024;
      (children[ppid] ??= []).add(pid);
    }
    if (!rss.containsKey(rootPid)) return;
    var total = 0;
    var count = 0;
    final pending = [rootPid];
    while (pending.isNotEmpty) {
      final pid = pending.removeLast();
      total += rss[pid] ?? 0;
      count++;
      pending.addAll(children[pid] ?? const []);
    }
    if (total > peakBytes) peakBytes = total;
    if (count > peakProcesses) peakProcesses = count;
  }
}

/// Result of [runMeasured].
class TreeMeasurement {
  TreeMeasurement(this.wall, this.peakRssBytes, this.rootPeakRssBytes, this.stdout, this.stderr);

  final Duration wall;

  /// Peak RSS of the process tree: the larger of the sampled tree peak and
  /// [rootPeakRssBytes].
  final int? peakRssBytes;

  /// Exact peak RSS of the root process from `/usr/bin/time`, if available.
  final int? rootPeakRssBytes;
  final String stdout;
  final String stderr;
}

final bool _hasTime = !Platform.isWindows && File('/usr/bin/time').existsSync();

/// Runs [executable] with [args] to completion, measuring its wall time and
/// the peak RSS of its process tree. Throws on a non-zero exit code.
Future<TreeMeasurement> runMeasured(String executable, List<String> args, {String? workingDirectory}) async {
  final command = [
    if (_hasTime) ...['/usr/bin/time', Platform.isMacOS ? '-l' : '-v'],
    executable,
    ...args
  ];
  final sw = Stopwatch()..start();
  final process = await Process.start(command.first, command.sublist(1), workingDirectory: workingDirectory);
  final sampler = TreeRssSampler(process.pid)..start();
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  final exit = await process.exitCode;
  sw.stop();
  await sampler.stop();
  final stdoutText = await out;
  final stderrText = await err;
  if (exit != 0) {
    throw ProcessException(executable, args, 'exit code $exit\n$stdoutText\n$stderrText', exit);
  }
  final root = _hasTime ? parseTimeRss(stderrText) : null;
  final sampled = sampler.peakBytes == 0 ? null : sampler.peakBytes;
  final peak = [root, sampled].whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a);
  return TreeMeasurement(sw.elapsed, peak, root, stdoutText, stderrText);
}

/// The peak RSS printed by `/usr/bin/time -l` (macOS, bytes) or `-v` (GNU,
/// kilobytes), in bytes.
int? parseTimeRss(String timeOutput) {
  final mac = RegExp(r'(\d+)\s+maximum resident set size').firstMatch(timeOutput);
  if (mac != null) return int.parse(mac.group(1)!);
  final gnu = RegExp(r'Maximum resident set size \(kbytes\): (\d+)').firstMatch(timeOutput);
  return gnu == null ? null : int.parse(gnu.group(1)!) * 1024;
}
