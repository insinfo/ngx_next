// Running the Dart tools, and stopping child processes of `ngx serve`,
// including their descendants.
//
// On Windows the `dart` executable is a launcher: `dart file.dart` runs the
// program in a separate VM process (Windows has no exec()), so the pid of
// the Process started by the dev server is not the pid of the program, and
// TerminateProcess on it leaves the VM running (with its port open). The
// whole process tree is terminated with `taskkill /T` instead. On POSIX
// `dart` replaces itself with the VM, so signalling the child is enough.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Runs a Dart tool to completion, decoding its output as UTF-8, which Dart
/// programs write on every platform ([Process.run] would decode it with the
/// ANSI code page on Windows).
Future<ProcessResult> runTool(String executable, List<String> arguments, {String? workingDirectory}) =>
    Process.run(executable, arguments,
        workingDirectory: workingDirectory,
        stdoutEncoding: const Utf8Codec(allowMalformed: true),
        stderrEncoding: const Utf8Codec(allowMalformed: true));

/// Terminates [process] and, on Windows, every process it started.
///
/// On POSIX sends [signal]. On Windows there are no signals for console
/// programs: the tree is always terminated forcibly.
Future<void> killProcessTree(Process process, {ProcessSignal signal = ProcessSignal.sigterm}) async {
  if (!Platform.isWindows) {
    process.kill(signal);
    return;
  }
  try {
    // /T: the process and its descendants; /F: forcibly. Fails harmlessly
    // when the process has already exited.
    final r = await Process.run('taskkill', ['/PID', '${process.pid}', '/T', '/F']);
    if (r.exitCode == 0) return;
  } on ProcessException {
    // taskkill missing (unusual Windows installs): fall back below.
  }
  process.kill(ProcessSignal.sigkill);
}

/// Asks [process] to stop with SIGTERM (POSIX), waits up to [grace], then
/// kills it; on Windows its whole tree is terminated right away. Completes
/// with the exit code.
Future<int> stopProcess(Process process, {Duration grace = const Duration(seconds: 2)}) async {
  await killProcessTree(process);
  try {
    return await process.exitCode.timeout(grace);
  } on TimeoutException {
    await killProcessTree(process, signal: ProcessSignal.sigkill);
    return process.exitCode;
  }
}
