// Port of angular/packages/animations/browser/src/warning_helpers.ts.
import '../../common/util/console.dart' show consoleWarn;

String _createListOfWarnings(List<String> warnings) {
  const lineStart = '\n - ';
  return '$lineStart${warnings.where((w) => w.isNotEmpty).join(lineStart)}';
}

void warnValidation(List<String> warnings) {
  consoleWarn('animation validation warnings:${_createListOfWarnings(warnings)}');
}

void warnTriggerBuild(String name, List<String> warnings) {
  consoleWarn('The animation trigger "$name" has built with the following warnings:${_createListOfWarnings(warnings)}');
}

void warnRegister(List<String> warnings) {
  consoleWarn('Animation built with the following warnings:${_createListOfWarnings(warnings)}');
}

void triggerParsingWarnings(String name, List<String> warnings) {
  consoleWarn(
      'Animation parsing for the $name trigger presents the following warnings:${_createListOfWarnings(warnings)}');
}

void pushUnrecognizedPropertiesWarning(List<String> warnings, List<String> props) {
  if (props.isNotEmpty) {
    warnings.add('The following provided properties are not recognized: ${props.join(', ')}');
  }
}
