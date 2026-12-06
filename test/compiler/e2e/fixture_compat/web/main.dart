import 'package:fixture/app.dart';
import 'package:fixture/app.template.dart' as app;
import 'package:ngx_next/compat/ngdart/angular.dart';

import 'main.template.dart' as ng;

@GenerateInjector([ValueProvider.forToken(appTitle, 'Fixture')])
final InjectorFactory rootInjector = ng.rootInjector$Injector;

void main() {
  runApp(app.AppComponentNgFactory, createInjector: rootInjector);
}
