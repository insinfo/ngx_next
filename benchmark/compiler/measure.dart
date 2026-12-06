// Runs a process and measures its wall time and peak RSS (through
// `/usr/bin/time -l` on macOS / `-v` on Linux when available).
import 'dart:io';

class Measurement {
  Measurement(this.wall, this.peakRssBytes, this.stdout, this.stderr);
  final Duration wall;

  /// Null when `/usr/bin/time` is not available.
  final int? peakRssBytes;
  final String stdout;
  final String stderr;
}

final bool _hasTime = !Platform.isWindows && File('/usr/bin/time').existsSync();

Future<Measurement> measure(String executable, List<String> args, {String? workingDirectory}) async {
  final List<String> command;
  if (_hasTime) {
    command = ['/usr/bin/time', Platform.isMacOS ? '-l' : '-v', executable, ...args];
  } else {
    command = [executable, ...args];
  }
  final sw = Stopwatch()..start();
  final result = await Process.run(command.first, command.sublist(1), workingDirectory: workingDirectory);
  sw.stop();
  final out = result.stdout as String;
  final err = result.stderr as String;
  if (result.exitCode != 0) {
    throw ProcessException(executable, args, 'exit code ${result.exitCode}\n$out\n$err', result.exitCode);
  }
  return Measurement(sw.elapsed, _hasTime ? _parseRss(err) : null, out, err);
}

int? _parseRss(String timeOutput) {
  if (Platform.isMacOS) {
    // "  123456789  maximum resident set size" (bytes).
    final m = RegExp(r'(\d+)\s+maximum resident set size').firstMatch(timeOutput);
    return m == null ? null : int.parse(m.group(1)!);
  }
  // GNU time: "Maximum resident set size (kbytes): 12345".
  final m = RegExp(r'Maximum resident set size \(kbytes\): (\d+)').firstMatch(timeOutput);
  return m == null ? null : int.parse(m.group(1)!) * 1024;
}

/// Median of [values].
double median(List<num> values) {
  final sorted = [for (final v in values) v.toDouble()]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

String mb(int? bytes) => bytes == null ? 'n/a' : '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
