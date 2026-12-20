/// ngx_next common: pipes, classic directives, locale-aware formatting and
/// the iterable/key-value differs.
///
/// Mirrors `@angular/common` (CommonModule directives/pipes, i18n API) plus
/// the differs of `@angular/core` used by them.
library;

import 'directives/ng_class.dart';
import 'directives/ng_component_outlet.dart';
import 'directives/ng_for_of.dart';
import 'directives/ng_if.dart';
import 'directives/ng_plural.dart';
import 'directives/ng_style.dart';
import 'directives/ng_switch.dart';
import 'directives/ng_template_outlet.dart';
import 'pipes/async_pipe.dart';
import 'pipes/case_conversion_pipes.dart';
import 'pipes/date_pipe.dart';
import 'pipes/i18n_plural_pipe.dart';
import 'pipes/i18n_select_pipe.dart';
import 'pipes/json_pipe.dart';
import 'pipes/keyvalue_pipe.dart';
import 'pipes/number_pipe.dart';
import 'pipes/slice_pipe.dart';

// Directives.
export 'directives/ng_class.dart' show NgClass;
export 'directives/ng_component_outlet.dart' show NgComponentOutlet;
export 'directives/ng_for_of.dart' show NgFor, NgForOf, NgForOfContext;
export 'directives/ng_if.dart' show NgIf, NgIfContext;
export 'directives/ng_optimized_image/image_loader.dart'
    show
        IMAGE_LOADER,
        ImageLoader,
        ImageLoaderConfig,
        provideCloudflareLoader,
        provideCloudinaryLoader,
        provideImageKitLoader,
        provideImgixLoader,
        provideNetlifyLoader;
export 'directives/ng_optimized_image/image_services.dart' show PRECONNECT_CHECK_BLOCKLIST;
export 'directives/ng_optimized_image/ng_optimized_image.dart' show ImagePlaceholderConfig, NgOptimizedImage;
export 'directives/ng_plural.dart' show NgPlural, NgPluralCase;
export 'directives/ng_style.dart' show NgStyle;
export 'directives/ng_switch.dart' show NgSwitch, NgSwitchCase, NgSwitchDefault, SwitchView;
export 'directives/ng_template_outlet.dart' show NgTemplateOutlet;

// Differs (`@angular/core` change_detection/differs).
export 'differs/default_iterable_differ.dart' show DefaultIterableDiffer, DefaultIterableDifferFactory;
export 'differs/default_keyvalue_differ.dart' show DefaultKeyValueDiffer, DefaultKeyValueDifferFactory;
export 'differs/iterable_differs.dart'
    show
        IterableChangeRecord,
        IterableChanges,
        IterableDiffer,
        IterableDifferFactory,
        IterableDiffers,
        NgIterable,
        TrackByFunction,
        injectIterableDiffers;
export 'differs/keyvalue_differs.dart'
    show
        KeyValueChangeRecord,
        KeyValueChanges,
        KeyValueDiffer,
        KeyValueDifferFactory,
        KeyValueDiffers,
        injectKeyValueDiffers;

// Errors.
export 'errors.dart' show RuntimeError, RuntimeErrorCode;

// i18n.
export 'i18n/format_date.dart' show formatDate;
export 'i18n/format_number.dart' show formatCurrency, formatNumber, formatPercent;
export 'i18n/locale_data_api.dart';
export 'i18n/localization.dart' show NgLocaleLocalization, NgLocalization, getPluralCategory, injectNgLocalization;
export '../../locales/en.dart' show localeEn, localeEnExtra;

// Pipes.
export 'pipe_transform.dart' show PipeTransform;
export 'pipes/async_pipe.dart' show AsyncPipe;
export 'pipes/case_conversion_pipes.dart' show LowerCasePipe, TitleCasePipe, UpperCasePipe;
export 'pipes/date_pipe.dart' show DATE_PIPE_DEFAULT_OPTIONS, DATE_PIPE_DEFAULT_TIMEZONE, DatePipe;
export 'pipes/date_pipe_config.dart' show DatePipeConfig;
export 'pipes/i18n_plural_pipe.dart' show I18nPluralPipe;
export 'pipes/i18n_select_pipe.dart' show I18nSelectPipe;
export 'pipes/json_pipe.dart' show JsonPipe;
export 'pipes/keyvalue_pipe.dart' show KeyValue, KeyValueComparator, KeyValuePipe, defaultComparator;
export 'pipes/number_pipe.dart' show CurrencyPipe, DecimalPipe, PercentPipe;
export 'pipes/slice_pipe.dart' show SlicePipe;

/// A collection of Angular directives that are likely to be used in each
/// and every Angular application (Angular's `COMMON_DIRECTIVES`, exported by
/// `CommonModule`).
const List<Type> COMMON_DIRECTIVES = <Type>[
  NgClass,
  NgComponentOutlet,
  NgForOf,
  NgIf,
  NgTemplateOutlet,
  NgStyle,
  NgSwitch,
  NgSwitchCase,
  NgSwitchDefault,
  NgPlural,
  NgPluralCase,
];

/// A collection of Angular pipes that are likely to be used in each and
/// every application (Angular's `COMMON_PIPES`).
const List<Type> COMMON_PIPES = <Type>[
  AsyncPipe,
  UpperCasePipe,
  LowerCasePipe,
  JsonPipe,
  SlicePipe,
  DecimalPipe,
  PercentPipe,
  TitleCasePipe,
  CurrencyPipe,
  DatePipe,
  I18nPluralPipe,
  I18nSelectPipe,
  KeyValuePipe,
];

/// Angular's `CommonModule`: every common directive and pipe, usable in a
/// component's `imports`.
const List<Type> CommonModule = <Type>[...COMMON_DIRECTIVES, ...COMMON_PIPES];
