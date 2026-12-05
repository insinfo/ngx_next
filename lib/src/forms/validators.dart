// Port of angular/packages/forms/src/validators.ts.
import 'dart:async';

import '../common/util/js.dart' show jsParseFloat, jsToString;
import '../core/di/injector.dart';
import '../core/view/view.dart' show ngDevModeEnabled;
import 'directives/validators.dart';
import 'errors.dart';
import 'model/model.dart';

bool _isEmptyInputValue(Object? value) => value == null || _lengthOrSize(value) == 0;

/// Extract the length property in case it's an array or a string. Extract
/// the size property in case it's a set. Return null otherwise.
int? _lengthOrSize(Object? value) {
  if (value == null) return null;
  if (value is String) return value.length;
  if (value is List) return value.length;
  if (value is Set) return value.length;
  return null;
}

/// An [InjectionToken] for registering additional synchronous validators
/// used with [AbstractControl]s (a multi provider of [Validator]s and/or
/// [ValidatorFn]s).
///
/// ```dart
/// @Directive(
///   selector: '[customValidator]',
///   providers: [ExistingProvider(NG_VALIDATORS, CustomValidatorDirective, multi: true)],
/// )
/// class CustomValidatorDirective implements Validator { ... }
/// ```
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> NG_VALIDATORS = InjectionToken<List<Object?>>('NgValidators');

/// An [InjectionToken] for registering additional asynchronous validators
/// used with [AbstractControl]s (a multi provider of [AsyncValidator]s and/or
/// [AsyncValidatorFn]s).
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> NG_ASYNC_VALIDATORS = InjectionToken<List<Object?>>('NgAsyncValidators');

/// A regular expression that matches valid e-mail addresses.
///
/// At a high level, this regexp matches e-mail addresses of the format
/// `local-part@tld`, where:
/// - `local-part` consists of one or more of the allowed characters
///   (alphanumeric and some punctuation symbols).
/// - `local-part` cannot begin or end with a period (`.`).
/// - `local-part` cannot be longer than 64 characters.
/// - `tld` consists of one or more `labels` separated by periods (`.`). For
///   example `localhost` or `foo.com`.
/// - A `label` consists of one or more of the allowed characters
///   (alphanumeric, dashes (`-`) and periods (`.`)).
/// - A `label` cannot begin or end with a dash (`-`) or a period (`.`).
/// - A `label` cannot be longer than 63 characters.
/// - The whole address cannot be longer than 254 characters.
///
/// This regexp is a port of the one used by Angular (same as the WHATWG
/// HTML spec "valid e-mail address" regexp, with length limits).
final RegExp emailRegExp = RegExp(
    r"^(?=.{1,254}$)(?=.{1,64}@)[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+)*@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$");

/// Provides a set of built-in validators that can be used by form controls.
///
/// A validator is a function that processes a [FormControl] or collection
/// of controls and returns an error map or null. A null map means that
/// validation has passed.
abstract final class Validators {
  /// Validator that requires the control's value to be greater than or equal
  /// to the provided number.
  ///
  /// Returns a validator function that returns an error map with the `min`
  /// property if the validation check fails, otherwise `null`.
  static ValidatorFn min(num min) => minValidator(min);

  /// Validator that requires the control's value to be less than or equal to
  /// the provided number.
  static ValidatorFn max(num max) => maxValidator(max);

  /// Validator that requires the control have a non-empty value.
  ///
  /// Returns an error map with the `required` property if the validation
  /// check fails, otherwise `null`.
  static ValidationErrors? required(AbstractControl<Object?> control) => requiredValidator(control);

  /// Validator that requires the control's value be true. This validator is
  /// commonly used for required checkboxes.
  static ValidationErrors? requiredTrue(AbstractControl<Object?> control) => requiredTrueValidator(control);

  /// Validator that requires the control's value pass an email validation
  /// test.
  ///
  /// Tests the value using a regular expression pattern suitable for common
  /// use cases ([emailRegExp]). The pattern is based on the definition of a
  /// valid email address in the WHATWG HTML specification with some
  /// enhancements to incorporate more RFC rules.
  static ValidationErrors? email(AbstractControl<Object?> control) => emailValidator(control);

  /// Validator that requires the number of items in the control's value to
  /// be greater than or equal to the provided minimum length. This validator
  /// is also provided by default if you use the HTML5 `minlength` attribute.
  /// Note that the `minLength` validator is intended to be used only for
  /// types that have a numeric `length` or `size` property, such as strings,
  /// lists or sets. The `minLength` validator logic is also not invoked for
  /// values when their `length` or `size` property is 0.
  static ValidatorFn minLength(int minLength) => minLengthValidator(minLength);

  /// Validator that requires the number of items in the control's value to
  /// be less than or equal to the provided maximum length.
  static ValidatorFn maxLength(int maxLength) => maxLengthValidator(maxLength);

  /// Validator that requires the control's value to match a regex pattern.
  ///
  /// [pattern] is a `String` (wrapped with `^` and `$` when missing) or a
  /// [RegExp] (used as is).
  static ValidatorFn pattern(Object? pattern) => patternValidator(pattern);

  /// Validator that performs no operation.
  static ValidationErrors? nullValidator(AbstractControl<Object?> control) => null;

  /// Compose multiple validators into a single function that returns the
  /// union of the individual error maps for the provided control.
  ///
  /// Returns a validator function that returns an error map with the merged
  /// error maps of the validators if the validation check fails, otherwise
  /// `null`.
  static ValidatorFn? compose(List<ValidatorFn?>? validators) => _compose(validators);

  /// Compose multiple async validators into a single function that returns
  /// the union of the individual error objects for the provided control.
  static AsyncValidatorFn? composeAsync(List<AsyncValidatorFn?>? validators) => _composeAsync(validators);
}

double _parseFloat(Object value) => value is num ? value.toDouble() : jsParseFloat(jsToString(value));

/// Validator that requires the control's value to be greater than or equal
/// to the provided number.
ValidatorFn minValidator(num min) {
  return (AbstractControl<Object?> control) {
    final v = control.value;
    if (v == null) return null; // don't validate empty values to allow optional controls
    final value = _parseFloat(v);
    return !value.isNaN && value < min
        ? {
            'min': {'min': min, 'actual': v}
          }
        : null;
  };
}

/// Validator that requires the control's value to be less than or equal to
/// the provided number.
ValidatorFn maxValidator(num max) {
  return (AbstractControl<Object?> control) {
    final v = control.value;
    if (v == null) return null; // don't validate empty values to allow optional controls
    final value = _parseFloat(v);
    return !value.isNaN && value > max
        ? {
            'max': {'max': max, 'actual': v}
          }
        : null;
  };
}

/// Validator that requires the control have a non-empty value.
ValidationErrors? requiredValidator(AbstractControl<Object?> control) =>
    _isEmptyInputValue(control.value) ? {'required': true} : null;

/// Validator that requires the control's value be true. This validator is
/// commonly used for required checkboxes.
ValidationErrors? requiredTrueValidator(AbstractControl<Object?> control) =>
    control.value == true ? null : {'required': true};

/// Validator that requires the control's value pass an email validation
/// test.
ValidationErrors? emailValidator(AbstractControl<Object?> control) {
  final value = control.value;
  if (_isEmptyInputValue(value)) {
    return null; // don't validate empty values to allow optional controls
  }
  return emailRegExp.hasMatch(value is String ? value : jsToString(value)) ? null : {'email': true};
}

/// `control.value?.length ?? lengthOrSize(control.value)`: any value with a
/// numeric `length` (strings, lists and other iterables) or `size` (sets).
int? _valueLength(Object? value) {
  if (value == null) return null;
  if (value is String) return value.length;
  if (value is Iterable) return value.length;
  return _lengthOrSize(value);
}

/// Validator that requires the number of items in the control's value to be
/// greater than or equal to the provided minimum length.
ValidatorFn minLengthValidator(num minLength) {
  return (AbstractControl<Object?> control) {
    final length = _valueLength(control.value);
    if (length == null || length == 0) {
      // don't validate empty values to allow optional controls
      // don't validate values without `length` or `size` property
      return null;
    }
    return length < minLength
        ? {
            'minlength': {'requiredLength': minLength, 'actualLength': length}
          }
        : null;
  };
}

/// Validator that requires the number of items in the control's value to be
/// less than or equal to the provided maximum length.
ValidatorFn maxLengthValidator(num maxLength) {
  return (AbstractControl<Object?> control) {
    final length = _valueLength(control.value);
    if (length != null && length > maxLength) {
      return {
        'maxlength': {'requiredLength': maxLength, 'actualLength': length}
      };
    }
    return null;
  };
}

/// JavaScript's `RegExp.prototype.toString()` (`/source/flags`).
String regExpToJsString(RegExp r) {
  final flags = StringBuffer();
  if (!r.isCaseSensitive) flags.write('i');
  if (r.isMultiLine) flags.write('m');
  if (r.isDotAll) flags.write('s');
  if (r.isUnicode) flags.write('u');
  return '/${r.pattern}/$flags';
}

/// Validator that requires the control's value to match a regex pattern.
ValidatorFn patternValidator(Object? pattern) {
  if (pattern == null || pattern == '') return Validators.nullValidator;
  final RegExp regex;
  final String regexStr;
  if (pattern is String) {
    final b = StringBuffer();
    if (!pattern.startsWith('^')) b.write('^');
    b.write(pattern);
    if (!pattern.endsWith(r'$')) b.write(r'$');
    regexStr = b.toString();
    regex = RegExp(regexStr);
  } else if (pattern is RegExp) {
    regexStr = regExpToJsString(pattern);
    regex = pattern;
  } else {
    throw ArgumentError.value(pattern, 'pattern', 'Expected a String or a RegExp');
  }
  return (AbstractControl<Object?> control) {
    final value = control.value;
    if (_isEmptyInputValue(value)) {
      return null; // don't validate empty values to allow optional controls
    }
    return regex.hasMatch(value is String ? value : jsToString(value))
        ? null
        : {
            'pattern': {'requiredPattern': regexStr, 'actualValue': value}
          };
  };
}

/// Function that has `ValidatorFn` shape, but performs no operation.
ValidationErrors? nullValidator(AbstractControl<Object?> control) => null;

/// Converts the result of an async validator (a `Future` or a `Stream` of
/// validation errors) to a [Stream] (Angular's `toObservable`).
Stream<ValidationErrors?> validatorResultToStream(Object? value) {
  if (value is Future) return value.asStream().map(_toValidationErrors);
  if (value is Stream) {
    if (value is Stream<ValidationErrors?>) return value;
    return value.map(_toValidationErrors);
  }
  var errorMessage = 'Expected async validator to return Promise or Observable.';
  // JavaScript's `typeof value === 'object'` is also true for null.
  if (value == null || value is Map) {
    errorMessage += ' Are you using a synchronous validator where an async validator is expected?';
  }
  throw RuntimeError(FormsErrorCode.wrongValidatorReturnType, ngDevModeEnabled ? errorMessage : '');
}

ValidationErrors? _toValidationErrors(Object? value) {
  if (value == null || value is ValidationErrors) return value as ValidationErrors?;
  if (value is Map) return Map<String, Object?>.from(value);
  throw ArgumentError.value(value, 'errors', 'An async validator must emit a Map<String, Object?> or null');
}

ValidationErrors? _mergeErrors(List<ValidationErrors?> arrayOfErrors) {
  Map<String, Object?>? res;
  for (final errors in arrayOfErrors) {
    if (errors != null) (res ??= <String, Object?>{}).addAll(errors);
  }
  return res == null || res.isEmpty ? null : res;
}

/// Given the list of validators that may contain both functions as well as
/// classes, return the list of validator functions (convert validator
/// classes into validator functions). This is needed to have consistent
/// structure in validators list before composing them.
List<ValidatorFn> normalizeValidators(List<Object?> validators) => [
      for (final v in validators)
        if (v is Validator) v.validate else v as ValidatorFn,
    ];

/// Async counterpart of [normalizeValidators].
List<AsyncValidatorFn> normalizeAsyncValidators(List<Object?> validators) => [
      for (final v in validators)
        if (v is AsyncValidator) v.validate else v as AsyncValidatorFn,
    ];

ValidatorFn? _compose(List<ValidatorFn?>? validators) {
  if (validators == null) return null;
  final present = <ValidatorFn>[
    for (final v in validators)
      if (v != null) v,
  ];
  if (present.isEmpty) return null;
  return (AbstractControl<Object?> control) {
    Map<String, Object?>? res;
    for (var i = 0; i < present.length; i++) {
      final errors = present[i](control);
      if (errors != null) (res ??= <String, Object?>{}).addAll(errors);
    }
    return res == null || res.isEmpty ? null : res;
  };
}

/// Accepts a list of validators of different possible shapes ([Validator]
/// and [ValidatorFn]), normalizes the list (converts everything to
/// [ValidatorFn]) and merges them into a single validator function.
ValidatorFn? composeValidators(List<Object?>? validators) =>
    validators != null ? _compose(normalizeValidators([for (final v in validators) if (v != null) v])) : null;

AsyncValidatorFn? _composeAsync(List<AsyncValidatorFn?>? validators) {
  if (validators == null) return null;
  final present = <AsyncValidatorFn>[
    for (final v in validators)
      if (v != null) v,
  ];
  if (present.isEmpty) return null;
  return (AbstractControl<Object?> control) {
    final streams = [for (final v in present) validatorResultToStream(v(control))];
    return _forkJoin(streams).map(_mergeErrors);
  };
}

/// Accepts a list of async validators of different possible shapes
/// ([AsyncValidator] and [AsyncValidatorFn]), normalizes the list and
/// merges them into a single validator function.
AsyncValidatorFn? composeAsyncValidators(List<Object?>? validators) => validators != null
    ? _composeAsync(normalizeAsyncValidators([for (final v in validators) if (v != null) v]))
    : null;

/// RxJS `forkJoin` over streams: waits for every source to complete, then
/// emits the list of their last values and completes. Completes without
/// emitting when a source completes without emitting; errors as soon as a
/// source errors (cancelling the others).
Stream<List<T>> _forkJoin<T>(List<Stream<T>> sources) {
  late final StreamController<List<T>> controller;
  final subscriptions = <StreamSubscription<T>>[];
  controller = StreamController<List<T>>(
    sync: true,
    onListen: () {
      final n = sources.length;
      final values = List<T?>.filled(n, null);
      final hasValue = List<bool>.filled(n, false);
      var remainingCompletions = n;
      var remainingEmissions = n;
      if (n == 0) {
        controller.close();
        return;
      }
      for (var i = 0; i < n; i++) {
        final index = i;
        var done = false;
        subscriptions.add(sources[i].listen(
          (value) {
            if (!hasValue[index]) {
              hasValue[index] = true;
              remainingEmissions--;
            }
            values[index] = value;
          },
          onError: (Object e, StackTrace st) {
            for (final s in subscriptions) {
              s.cancel();
            }
            controller.addError(e, st);
            controller.close();
          },
          onDone: () {
            if (done) return;
            done = true;
            remainingCompletions--;
            if (!hasValue[index]) {
              // A source completed without a value: forkJoin completes empty.
              for (final s in subscriptions) {
                s.cancel();
              }
              controller.close();
              return;
            }
            if (remainingCompletions == 0 && remainingEmissions == 0) {
              controller.add(List<T>.from(values));
              controller.close();
            }
          },
        ));
      }
    },
    onCancel: () {
      for (final s in subscriptions) {
        s.cancel();
      }
    },
  );
  return controller.stream;
}

/// Merges raw control validators with a given directive validator and
/// returns the combined list of validators as an array.
List<Object?> mergeValidators(Object? controlValidators, Object dirValidator) {
  if (controlValidators == null) return [dirValidator];
  return controlValidators is List ? [...controlValidators, dirValidator] : [controlValidators, dirValidator];
}

/// Retrieves the list of raw synchronous validators attached to a given
/// control.
Object? getControlValidators(AbstractControl<Object?> control) => control.rawValidators;

/// Retrieves the list of raw asynchronous validators attached to a given
/// control.
Object? getControlAsyncValidators(AbstractControl<Object?> control) => control.rawAsyncValidators;

/// Accepts a singleton validator, a list, or null, and returns a list type
/// with the provided validators.
List<Object?> makeValidatorsArray(Object? validators) {
  if (validators == null) return <Object?>[];
  return validators is List ? List<Object?>.of(validators) : <Object?>[validators];
}

/// Determines whether a validator or validators list has a given validator.
bool hasValidatorIn(Object? validators, Object validator) =>
    validators is List ? validators.contains(validator) : validators == validator;

/// Combines two lists of validators into one. If there are duplicates, they
/// will be removed.
List<Object?> addValidatorsTo(Object validators, Object? currentValidators) {
  final current = makeValidatorsArray(currentValidators);
  final validatorsToAdd = makeValidatorsArray(validators);
  for (final v in validatorsToAdd) {
    // Note: if there are duplicate entries in the new validators list, only
    // the first one would be added to the current list of validators.
    // Duplicate ones would be ignored since `hasValidator` would detect the
    // presence of a validator function and we update the current list in
    // place.
    if (!hasValidatorIn(current, v!)) current.add(v);
  }
  return current;
}

/// Removes [validators] from [currentValidators].
List<Object?> removeValidatorsFrom(Object validators, Object? currentValidators) =>
    makeValidatorsArray(currentValidators).where((v) => !hasValidatorIn(validators, v!)).toList();
