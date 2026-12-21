// The table of the files of the build: port of the Angular CLI's
// `generateBuildStatsTable` and `formatSize`
// (angular-cli/packages/angular/build/src/utils/stats-table.ts,
// utils/format-bytes.ts, @angular/build 22.3.0).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The estimated transfer sizes are those of the files compressed with gzip
// (level 9); the CLI compresses them with Brotli.
// TODO(application): Brotli, for the estimated transfer sizes of the CLI (there
// is no Brotli encoder in dart:io; it needs a port).
import 'dart:io';
import 'dart:math' as math;

/// A row of the table.
class BundleStats {
  const BundleStats({required this.initial, required this.file, required this.name, required this.rawSize, this.transferSize});

  final bool initial;
  final String file;
  final String name;
  final int rawSize;
  final int? transferSize;
}

/// `formatSize`.
String formatSize(int size) {
  if (size <= 0) return '0 bytes';
  const abbreviations = ['bytes', 'kB', 'MB', 'GB'];
  final index = (math.log(size) / math.log(1000)).floor();
  final rounded = size / math.pow(1000, index);
  // bytes don't have a fraction
  return '${rounded.toStringAsFixed(index == 0 ? 0 : 2)} ${abbreviations[index]}';
}

/// The estimated transfer size of a file with [contents] (files under 1 kB
/// are not compressed, as in the CLI: they are seldom compressed in transit).
int estimatedTransferSize(List<int> contents) =>
    contents.length < 1024 ? contents.length : GZipCodec(level: 9).encode(contents).length;

const String _reset = '\x1B[0m';

String _style(String code, String s, bool colors) => colors ? '\x1B[${code}m$s$_reset' : s;

/// The table of [data] and [serverData] (`generateEsbuildBuildStatsTable`
/// without budgets): the files of the browser, then those of the server.
String generateBuildStatsTable(List<BundleStats> data,
    {required bool colors,
    required bool showTotalSize,
    required bool showEstimatedTransferSize,
    bool verbose = false,
    List<BundleStats> serverData = const []}) {
  final info = _buildStatsData(data,
      colors: colors, showTotalSize: showTotalSize, showEstimatedTransferSize: showEstimatedTransferSize, verbose: verbose);
  if (serverData.isNotEmpty) {
    String m(String x) => _style('35', x, colors);
    if (data.isNotEmpty) {
      info.insert(0, [m('Browser bundles')]);
      // Separators between the browser and the server.
      info.addAll([[], []]);
    }
    info
      ..add([m('Server bundles')])
      ..addAll(_buildStatsData(serverData,
          colors: colors, showTotalSize: false, showEstimatedTransferSize: false, verbose: verbose));
  }
  if (info.isEmpty) return '';
  return _tableText(info, colors);
}

List<List<String>> _buildStatsData(List<BundleStats> data,
    {required bool colors, required bool showTotalSize, required bool showEstimatedTransferSize, bool verbose = false}) {
  if (data.isEmpty) return [];
  String g(String x) => _style('32', x, colors);
  String c(String x) => _style('36', x, colors);
  String bold(String x) => _style('1', x, colors);
  String dim(String x) => _style('2', x, colors);

  final entry = <List<String>>[];
  final lazy = <List<String>>[];
  var initialTotalRawSize = 0;
  var lazyCount = 0;
  int? initialTotalTransferSize;
  const maxLazyChunks = 15;
  // Sort descending by raw size.
  final sorted = [...data]..sort((a, b) => b.rawSize.compareTo(a.rawSize));
  for (final s in sorted) {
    if (!s.initial && !verbose && lazy.length >= maxLazyChunks) {
      lazyCount++;
      continue;
    }
    final row = [
      g(s.file),
      dim(s.name),
      c(formatSize(s.rawSize)),
      if (showEstimatedTransferSize) c(s.transferSize == null ? '-' : formatSize(s.transferSize!)) else '',
    ];
    if (s.initial) {
      entry.add(row);
      initialTotalRawSize += s.rawSize;
      if (showEstimatedTransferSize && s.transferSize != null) {
        initialTotalTransferSize = (initialTotalTransferSize ?? 0) + s.transferSize!;
      }
    } else {
      lazy.add(row);
      lazyCount++;
    }
  }
  final info = <List<String>>[];
  final titles = ['Names', 'Raw size', if (showEstimatedTransferSize) 'Estimated transfer size'];
  if (entry.isNotEmpty) {
    info
      ..add(['Initial chunk files', ...titles].map(bold).toList())
      ..addAll(entry);
    if (showTotalSize) {
      info
        ..add([])
        ..add([
          ' ',
          'Initial total',
          formatSize(initialTotalRawSize),
          if (showEstimatedTransferSize)
            initialTotalTransferSize == null ? '-' : formatSize(initialTotalTransferSize),
        ].map(bold).toList());
    }
  }
  if (entry.isNotEmpty && lazy.isNotEmpty) info.add([]);
  if (lazy.isNotEmpty) {
    info
      ..add(['Lazy chunk files', ...titles].map(bold).toList())
      ..addAll(lazy);
    if (lazyCount > lazy.length) {
      info.add([
        dim('...and ${lazyCount - lazy.length} more lazy chunks files. Use "--verbose" to show all the files.'),
      ]);
    }
  }
  return info;
}

final RegExp _ansi = RegExp('\x1B\\[[0-9;]*m');

String _tableText(List<List<String>> info, bool colors) {
  bool skip(String value) => value.contains('...and ');
  int length(String s) => s.replaceAll(_ansi, '').length;
  final longest = <int>[];
  for (final item in info) {
    for (var i = 0; i < item.length; i++) {
      if (skip(item[i])) continue;
      while (longest.length <= i) {
        longest.add(0);
      }
      longest[i] = math.max(longest[i], length(item[i]));
    }
  }
  final separator = colors ? _style('2', ' | ', colors) : ' | ';
  final out = <String>[];
  for (final item in info) {
    for (var i = 0; i < longest.length && i < item.length; i++) {
      if (skip(item[i])) continue;
      final pad = ' ' * (longest[i] - length(item[i]));
      // Values in columns at index 2 and 3 (Raw and Estimated sizes) are always right aligned.
      item[i] = i >= 2 ? '$pad${item[i]}' : '${item[i]}$pad';
    }
    out.add(item.join(separator));
  }
  return out.join('\n');
}
