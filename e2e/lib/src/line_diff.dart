/// A unified-style line diff of [a] and [b] (LCS based): lines only in [a]
/// start with `-`, lines only in [b] with `+`, with [context] common lines
/// around each change. Empty when they are equal.
List<String> lineDiff(List<String> a, List<String> b, {int context = 2}) {
  // Common prefix/suffix first: DOM snapshots mostly differ in a few places.
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  if (start == endA && start == endB) return const [];
  final x = a.sublist(start, endA), y = b.sublist(start, endB);
  final n = x.length, m = y.length;
  // lcs[i][j]: LCS length of x[i..] and y[j..].
  final lcs = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      lcs[i][j] = x[i] == y[j] ? lcs[i + 1][j + 1] + 1 : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }
  final ops = <(String, String)>[];
  for (var k = start - context < 0 ? 0 : start - context; k < start; k++) {
    ops.add((' ', a[k]));
  }
  var i = 0, j = 0;
  while (i < n || j < m) {
    if (i < n && j < m && x[i] == y[j]) {
      ops.add((' ', x[i]));
      i++;
      j++;
    } else if (j < m && (i == n || lcs[i][j + 1] >= lcs[i + 1][j])) {
      ops.add(('+', y[j++]));
    } else {
      ops.add(('-', x[i++]));
    }
  }
  for (var k = endA; k < a.length && k < endA + context; k++) {
    ops.add((' ', a[k]));
  }
  // Keep the changes and their context.
  final keep = List<bool>.filled(ops.length, false);
  for (var k = 0; k < ops.length; k++) {
    if (ops[k].$1 != ' ') {
      for (var c = k - context; c <= k + context; c++) {
        if (c >= 0 && c < ops.length) keep[c] = true;
      }
    }
  }
  final out = <String>[];
  var skipped = false;
  for (var k = 0; k < ops.length; k++) {
    if (!keep[k]) {
      skipped = true;
      continue;
    }
    if (skipped && out.isNotEmpty) out.add('@@');
    skipped = false;
    out.add('${ops[k].$1}${ops[k].$2}');
  }
  return out;
}
