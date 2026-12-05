// Tokens of a server render, importable without the server renderer (e.g.
// by services that read the request on the server).
import '../../core/di/injector.dart';

/// Value of the `ng-server-context` attribute (e.g. 'ssr', 'ssg').
const InjectionToken<String> SERVER_CONTEXT = InjectionToken<String>('SERVER_CONTEXT');

/// The URL being rendered.
const InjectionToken<String> INITIAL_URL = InjectionToken<String>('INITIAL_URL');

/// Request headers/cookies for the render (optional, set by the server).
const InjectionToken<Map<String, String>> REQUEST_HEADERS = InjectionToken<Map<String, String>>('REQUEST_HEADERS');
