import 'package:ngx_next/core.dart';

import 'animations_demo.dart';
import 'blocks_demo.dart';
import 'i18n_demo.dart';

/// The root component has no i18n block, so it is hydrated (components with
/// i18n blocks are not: ngx has no `withI18nSupport()` yet).
@Component(
  selector: 'app-root',
  imports: [AnimationsDemo, I18nDemo, BlocksDemo],
  template: '''
<h1>Extras</h1>
<section id="i18n"><app-i18n></app-i18n></section>
<section id="animations"><app-animations></app-animations></section>
<section id="blocks"><app-blocks></app-blocks></section>
''',
)
class App {}
