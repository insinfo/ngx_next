/// The forms model: [AbstractControl], [FormControl], [FormGroup],
/// [FormRecord] and [FormArray].
///
/// Port of angular/packages/forms/src/model/. The four Angular files are
/// kept as `part`s of one library so that members Angular keeps internal to
/// the model (`_parent`, `_status`, the async-validation state, ...) stay
/// private, while members Angular's *directives* (and `@angular/forms/
/// signals` compat) reach across files are public without the leading
/// underscore (`pendingValue`, `forEachChild`, `syncPendingControls`, ...).
/// Those are marked "Framework-internal" in their docs.
///
/// ## Mapping of TypeScript types to Dart
///
/// * `AbstractControl<TValue>` → [AbstractControl]`<T>`. Dart generics are
///   covariant, so a `FormControl<String>` *is* an
///   `AbstractControl<Object?>`; validators receive
///   `AbstractControl<Object?>`.
/// * Typed `FormGroup<{a: FormControl<string>, ...}>`: Dart has no mapped
///   types (and its least-upper-bound inference would reject a
///   control-typed heterogeneous map), so [FormGroup] holds heterogeneous
///   `AbstractControl<Object?>` children; [FormRecord]`<C>` and
///   [FormArray]`<C>` are typed by their (homogeneous) control type exactly
///   like Angular's `FormRecord<TControl>` / `FormArray<TControl>`. Group
///   values are `Map<String, Object?>`, array values `List<Object?>`.
/// * `FormControl<T | null>` vs `{nonNullable: true}`: in Dart nullability is
///   part of `T`. `FormControl<String?>('x')` behaves like Angular's default
///   (reset() → null); `FormControl<String>('x')` cannot hold null, so it
///   always resets to its initial value, exactly like Angular's
///   `nonNullable: true`.
/// * `{value, disabled}` boxed form state → [FormControlState].
/// * `validatorOrOpts` (`ValidatorFn | ValidatorFn[] | AbstractControlOptions
///   | null`) is kept as a positional `Object?` accepting a [ValidatorFn], a
///   `List` of them, an [AbstractControlOptions]/[FormControlOptions] or null.
/// * `Observable` → synchronous, re-entrant broadcast [Stream]s
///   (`valueChanges`, `statusChanges`, `events`).
/// * Async validators return a `Future` or a `Stream` of
///   [ValidationErrors]`?` (Angular: `Promise | Observable`).
/// * `undefined` (argument omitted) vs `null`: methods whose behaviour
///   depends on the difference ([AbstractControl.reset]) use a sentinel
///   default value.
library;

import 'dart:async';

import '../../common/util/console.dart' show consoleWarn;
import '../../core/signals/signals.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../directives/validators.dart' show AsyncValidatorFn, ValidationErrors, ValidatorFn;
import '../errors.dart';
import '../util/event_emitter.dart';
import '../validators.dart';

part 'abstract_model.dart';
part 'form_array.dart';
part 'form_control.dart';
part 'form_group.dart';
