// Helpers for the compat specs.
import 'package:ngx_next/forms.dart';

typedef M = Map<String, Object?>;

/// Comparable view of errors: `[kind, context, control]` for compat errors,
/// `[kind, fieldTree, message]` otherwise (Angular compares with `toEqual`).
List<List<Object?>> ce(List<ValidationError> errors) => [
      for (final e in errors)
        if (e is CompatValidationError) [e.kind, e.context, e.control] else [e.kind, e.fieldTree, e.message],
    ];

/// The comparable view of a compat error.
List<Object?> compatError(String kind, Object? context, AbstractControl<Object?> control) => [kind, context, control];
