// Port of angular/packages/common/src/pipes/date_pipe_config.ts.

/// An interface that describes the date pipe configuration, which can be
/// provided using the `DATE_PIPE_DEFAULT_OPTIONS` token.
class DatePipeConfig {
  const DatePipeConfig({this.dateFormat, this.timezone});
  final String? dateFormat;
  final String? timezone;
}

/// The default date format of Angular date pipe, which corresponds to the
/// following format: `'MMM d,y'` (e.g. `Jun 15, 2015`)
const String DEFAULT_DATE_FORMAT = 'mediumDate'; // ignore: constant_identifier_names
