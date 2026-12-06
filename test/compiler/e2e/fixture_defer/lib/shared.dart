// Used both eagerly and by `@defer` blocks: loaded with the application.
import 'package:ngx_next/core.dart';

@Component(selector: 'shared-badge', template: '<i>shared-badge-marker</i>')
class SharedBadge {}

/// Referenced by app.dart's code: the import is eager, and so is
/// [OtherWidget], used by a `@defer` block only.
const String sharedVersion = '1';

@Component(selector: 'other-widget', template: '<i>other-widget-marker</i>')
class OtherWidget {}
