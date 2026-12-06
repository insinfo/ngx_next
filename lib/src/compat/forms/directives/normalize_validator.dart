// Ported from ngforms 5.0.0-dev.3
// `lib/src/directives/normalize_validator.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import 'validators.dart' show Validator, ValidatorFn;

ValidatorFn normalizeValidator(dynamic validator) {
  if (validator is Validator) {
    return (c) => validator.validate(c);
  } else if (validator is Function) {
    return validator as ValidatorFn;
  } else {
    // ignore: avoid_dynamic_calls
    return validator.call as ValidatorFn;
  }
}
