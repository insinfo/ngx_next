// Port of angular/packages/common/src/pipes/slice_pipe.ts.
import '../../core/metadata.dart';
import '../pipe_transform.dart';
import '../util/js.dart';
import 'invalid_pipe_argument_error.dart';

/// Creates a new `List` or `String` containing a subset (slice) of the
/// elements, with JavaScript `Array.prototype.slice` /
/// `String.prototype.slice` semantics (negative indexes count from the end).
///
/// ```html
/// <li *ngFor="let i of collection | slice:1:3">{{i}}</li>
/// ```
@Pipe('slice', pure: false)
class SlicePipe implements PipeTransform {
  const SlicePipe();

  /// [value] is a `List` or `String` to slice; [start] the starting index of
  /// the subset to return (a negative value counts from the end); [end] the
  /// ending index of the subset to return (exclusive, negative counts from
  /// the end, omitted means until the end).
  ///
  /// `T` is `String` or a `List<E>`; the result has the same type.
  T? transform<T>(T? value, int start, [int? end]) {
    if (value == null) return null;
    if (value is String) {
      final (from, to) = jsSliceRange(value.length, start, end);
      return value.substring(from, to) as T;
    }
    if (value is List) {
      final (from, to) = jsSliceRange(value.length, start, end);
      return value.sublist(from, to) as T;
    }
    throw invalidPipeArgumentError(SlicePipe, value);
  }
}
