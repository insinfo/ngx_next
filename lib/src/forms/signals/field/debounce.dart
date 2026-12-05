// Port of angular/packages/forms/signals/src/field/debounce.ts.
// ignore_for_file: non_constant_identifier_names
import '../../../core/signals/signals.dart';
import '../api/rules/metadata.dart';
import '../api/types.dart';

/// Metadata key holding the debouncer of a field.
final MetadataKey<Signal<Debouncer<Object?>?>, Debouncer<Object?>, Debouncer<Object?>?> DEBOUNCER =
    createMetadataKey<Debouncer<Object?>>();
