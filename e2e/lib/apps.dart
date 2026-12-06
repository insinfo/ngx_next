/// The e2e apps and their flows.
library;

import 'src/app_spec.dart';
import 'src/apps/extras.dart';
import 'src/apps/forms.dart';
import 'src/apps/router.dart';
import 'src/apps/showcase.dart';

export 'src/app_spec.dart';

final List<AppSpec> allApps = [showcase, forms, router, extras];
