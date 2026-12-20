// Which edits `ngx serve` can apply to the running page without reloading it
// (hot module replacement, as `ng serve` does for component templates and
// styles).
import '../compiler/ngx/program.dart';

/// The arguments of `@Component` whose change is only a change of the views.
const Set<String> _viewArguments = {'template', 'templateUrl', 'styles', 'styleUrl', 'styleUrls'};

/// Whether [after] is the library [before] with other templates or styles of
/// its components, and no other difference: the definitions generated for it
/// differ in their views only.
///
/// Like Angular's CLI, it compares the text around them: any other edit, even
/// of a comment, is not one.
bool onlyViewsChanged(LibraryNode before, LibraryNode after) {
  final a = _withoutViews(before), b = _withoutViews(after);
  return a != null && a == b;
}

/// The source of [library] without the values of the [_viewArguments]; null
/// when it has errors.
String? _withoutViews(LibraryNode library) {
  if (library.info.errors.isNotEmpty) return null;
  final spans = [
    for (final c in library.info.classes)
      for (final annotation in c.annotations)
        if (annotation.name == 'Component')
          for (final MapEntry(:key, :value) in (annotation.arguments?.named ?? const {}).entries)
            if (_viewArguments.contains(key)) (value.offset, value.end),
  ]..sort((x, y) => x.$1.compareTo(y.$1));
  final out = StringBuffer();
  var at = 0;
  for (final (start, end) in spans) {
    out
      ..write(library.source.substring(at, start))
      ..write('\x00');
    at = end;
  }
  out.write(library.source.substring(at));
  return out.toString();
}
