/// Signal forms: port of `@angular/forms/signals` (Angular v22).
///
/// ```dart
/// final model = signal<Map<String, Object?>>({'email': '', 'age': 0});
/// final f = form(model, (p) {
///   required(p['email']);
///   email(p.child<String>('email'));
///   min(p.child<int>('age'), 18);
/// });
/// f['email']().value.set('a@b.c');
/// f().valid(); // false: age < 18
/// ```
///
/// See `api/types.dart` for how Angular's proxy-based field trees map to
/// Dart (zero-cost extension types indexed with `[]`/`child<T>()`).
library;

export 'api/control.dart';
export 'api/di.dart' show SignalFormsConfig, provideSignalFormsConfig;
export 'api/rules/debounce.dart' show debounce;
export 'api/rules/disabled.dart' show disabled;
export 'api/rules/hidden.dart' show hidden;
export 'api/rules/metadata.dart'
    show
        metadata,
        MetadataReducer,
        MetadataKey,
        LimitKey,
        LimitSelectionKey,
        createMetadataKey,
        createReducedMetadataKey,
        createManagedMetadataKey,
        createManagedReducedMetadataKey,
        REQUIRED,
        MIN,
        MIN_DATE,
        MIN_NUMBER,
        MAX,
        MAX_DATE,
        MAX_NUMBER,
        MIN_LENGTH,
        MAX_LENGTH,
        PATTERN;
export 'api/rules/readonly.dart' show readonly;
export 'api/rules/validation/length.dart' show minLength, maxLength;
export 'api/rules/validation/min_max.dart' show min, max, minDate, maxDate;
export 'api/rules/validation/pattern.dart' show pattern, email;
export 'api/rules/validation/required.dart' show required;
export 'api/rules/validation/standard_schema.dart'
    show
        StandardSchemaV1,
        StandardSchemaResult,
        StandardSchemaIssue,
        StandardSchemaValidationError,
        standardSchemaError,
        validateStandardSchema;
export 'api/rules/validation/validate.dart' show validate, validateTree;
export 'api/rules/validation/validate_async.dart' show validateAsync, AsyncValidatorOptions, MapToErrorsFn;
export 'api/rules/validation/validate_http.dart' show validateHttp, HttpValidatorOptions;
export 'api/rules/validation/validation_errors.dart' hide setErrorFormField, attachFieldTree;
export 'api/structure.dart'
    show form, apply, applyEach, applyWhen, applyWhenValue, schema, submit, FormOptions, WebMcpToolOptions;
export 'api/transformed_value.dart';
export 'api/types.dart';
export 'errors.dart';
export 'util/abort.dart';
export 'webmcp/registration.dart' show provideExperimentalWebMcpForms;
export 'util/resource.dart'
    show
        Resource,
        ResourceRef,
        WritableResource,
        ResourceStatus,
        ResourceSnapshot,
        ResourceStreamItem,
        ResourceLoaderParams,
        ResourceParamsContext,
        ResourceParamsStatus,
        ResourceDependencyError,
        ResourceValueError,
        resource,
        debounced,
        DebounceTimer;
export 'directive/form_field.dart' show FormField, FORM_FIELD, FormFieldBindingOptions;
export 'directive/form_root.dart' show FormRoot;
export 'compat/compat.dart';
