// The declarations of a library shadow the names it imports. The generated
// library imports both: the imported ones are hidden there.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  late Directory dir;
  late BuildStats stats;

  setUpAll(() {
    dir = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'lib/models.dart': '''
class Item {
  final label = 'model';
}

class Unrelated {}
''',
      // `Host` and `Version` are names of core.dart, `Item` of models.dart.
      'lib/widgets.dart': '''
import 'package:ngx_next/core.dart';
import 'models.dart' show Item, Unrelated;
import 'models.dart' as models;

part 'part.dart';

@Component(selector: 'host-cmp', template: 'host {{ version.text }} {{ item.label }} {{ model.label }}')
class Host {
  Host(this.version);
  final Version version;
  @Input()
  Item item = Item();
  models.Item model = models.Item();
  Unrelated? unrelated;
}
''',
      'lib/part.dart': '''
part of 'widgets.dart';

@Injectable()
class Version {
  final text = 'v1';
}

@Injectable()
class Item {
  final label = 'local';
}
''',
      // `Item` is the exported one for the importers, the other one here.
      'lib/app.dart': '''
import 'package:ngx_next/core.dart' hide Host, Version;
import 'widgets.dart';

export 'models.dart';

@Component(selector: 'app-root', template: '<host-cmp [item]="item"/>', imports: [Host], providers: [Version, Item])
class App {
  App(this.item);
  final Item item;
}
''',
      'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/app.ngx.dart';

void main() {
  final fixture = TestBed.createComponent(AppNgDef)..detectChanges();
  print(textContentOf(fixture.nativeElement));
}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  test('builds', () => expect(stats.diagnostics, isEmpty));

  test('the names mean what they mean in the source', () async {
    final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect((result.stdout as String).trim(), 'host v1 local model');
  });
}
