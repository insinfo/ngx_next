// `Array.prototype.sort` is stable (ES2019); Dart's `List.sort` is not, so
// pipes that sort user data use this merge sort to keep JS ordering.

/// Sorts [list] in place with a stable merge sort.
void stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final n = list.length;
  if (n < 2) return;
  if (n <= 16) {
    // Binary-free insertion sort: stable and fast for small inputs.
    for (var i = 1; i < n; i++) {
      final v = list[i];
      var j = i - 1;
      while (j >= 0 && compare(list[j], v) > 0) {
        list[j + 1] = list[j];
        j--;
      }
      list[j + 1] = v;
    }
    return;
  }
  var src = List<T>.of(list);
  var dst = List<T>.of(list);
  for (var width = 1; width < n; width *= 2) {
    for (var lo = 0; lo < n; lo += 2 * width) {
      final mid = lo + width < n ? lo + width : n;
      final hi = lo + 2 * width < n ? lo + 2 * width : n;
      var i = lo;
      var j = mid;
      var k = lo;
      while (i < mid && j < hi) {
        if (compare(src[j], src[i]) < 0) {
          dst[k++] = src[j++];
        } else {
          dst[k++] = src[i++];
        }
      }
      while (i < mid) {
        dst[k++] = src[i++];
      }
      while (j < hi) {
        dst[k++] = src[j++];
      }
    }
    final t = src;
    src = dst;
    dst = t;
  }
  for (var i = 0; i < n; i++) {
    list[i] = src[i];
  }
}
