import 'async_stack_tagging.dart';

/// There is no `console.createTask` outside the browser.
ConsoleTaskRunner Function(String name)? consoleCreateTask() => null;
