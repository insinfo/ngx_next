// Ported from angular/packages/localize/tools/src/extract/translation_files/utils.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../messages.dart';

/// Consolidate messages into groups that have the same id.
///
/// Messages with the same id are grouped together so that we can quickly deduplicate messages when
/// rendering into translation files.
///
/// To ensure that messages are rendered in a deterministic order:
///  - the messages within a group are sorted by location (file path, then start position)
///  - the groups are sorted by the location of the first message in the group
///
/// [getMessageId] a function that will compute the message id of a message.
/// Returns an array of message groups, where each group is an array of messages that have the
/// same id.
List<List<ParsedMessage>> consolidateMessages(
  List<ParsedMessage> messages,
  String Function(ParsedMessage message) getMessageId,
) {
  final messageGroups = <MessageId, List<ParsedMessage>>{};
  for (final message in messages) {
    (messageGroups[getMessageId(message)] ??= <ParsedMessage>[]).add(message);
  }

  // Here we sort the messages within a group into location order.
  for (final group in messageGroups.values) {
    stableSort(group, compareLocations);
  }
  // Now we sort the groups by location of the first message in the group.
  final groups = messageGroups.values.toList();
  stableSort(groups, (a1, a2) => compareLocations(a1[0], a2[0]));
  return groups;
}

/// Does the given message have a location property?
bool hasLocation(ParsedMessage message) => message.location != null;

int compareLocations(ParsedMessage message1, ParsedMessage message2) {
  final location1 = message1.location;
  final location2 = message2.location;
  if (identical(location1, location2)) {
    return 0;
  }
  if (location1 == null) {
    return -1;
  }
  if (location2 == null) {
    return 1;
  }
  if (location1.file != location2.file) {
    return location1.file.compareTo(location2.file) < 0 ? -1 : 1;
  }
  if (location1.start.line != location2.start.line) {
    return location1.start.line < location2.start.line ? -1 : 1;
  }
  if (location1.start.column != location2.start.column) {
    return location1.start.column < location2.start.column ? -1 : 1;
  }
  return 0;
}

/// Sorts [list] in place with a *stable* merge sort (JS `Array.prototype.sort` is stable; Dart's
/// `List.sort` is not guaranteed to be).
void stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final n = list.length;
  if (n < 2) return;
  if (n <= 16) {
    // Insertion sort (stable) for small lists.
    for (var i = 1; i < n; i++) {
      final item = list[i];
      var j = i - 1;
      while (j >= 0 && compare(list[j], item) > 0) {
        list[j + 1] = list[j];
        j--;
      }
      list[j + 1] = item;
    }
    return;
  }
  var src = List<T>.of(list);
  var dst = List<T>.of(list);
  for (var width = 1; width < n; width *= 2) {
    for (var lo = 0; lo < n; lo += 2 * width) {
      final mid = lo + width < n ? lo + width : n;
      final hi = lo + 2 * width < n ? lo + 2 * width : n;
      var i = lo, j = mid, k = lo;
      while (i < mid && j < hi) {
        dst[k++] = compare(src[j], src[i]) < 0 ? src[j++] : src[i++];
      }
      while (i < mid) {
        dst[k++] = src[i++];
      }
      while (j < hi) {
        dst[k++] = src[j++];
      }
    }
    final tmp = src;
    src = dst;
    dst = tmp;
  }
  list.setRange(0, n, src);
}
