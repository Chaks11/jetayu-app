/// Where the app finds the jetayu backend.
///
/// Values come from `--dart-define` at build/run time, so the function key
/// never lives in source code or Git. Run the app with:
///
///   flutter run -d windows --dart-define-from-file=dart_defines.json
///
/// where dart_defines.json (git-ignored) contains:
///
///   { "JETAYU_FUNCTION_KEY": "your-function-key" }
///
/// To point at the backend running locally with `func start`, also add:
///
///   "JETAYU_API_BASE_URL": "http://localhost:7071/api"
///
/// (On the Android emulator, use http://10.0.2.2:7071/api instead.)
class ApiConfig {
  ApiConfig._();

  static const String _rawBaseUrl = String.fromEnvironment(
    'JETAYU_API_BASE_URL',
    defaultValue:
        'https://func-jetayu-dev-cp-d9hdfmgxhkddf4cj.eastus2-01.azurewebsites.net/api',
  );

  /// Base URL without a trailing slash, e.g. https://.../api
  static String get baseUrl => _rawBaseUrl.endsWith('/')
      ? _rawBaseUrl.substring(0, _rawBaseUrl.length - 1)
      : _rawBaseUrl;

  /// Azure Functions key, sent as the x-functions-key header.
  /// Temporary until Azure API Management sits in front of the backend.
  static const String functionKey = String.fromEnvironment('JETAYU_FUNCTION_KEY');

  /// True when talking to `func start` on this machine or the emulator host.
  /// Local runs don't check function keys.
  static bool get isLocal {
    final host = Uri.parse(baseUrl).host;
    return host == 'localhost' || host == '127.0.0.1' || host == '10.0.2.2';
  }

  /// Whether the app has what it needs to call the backend.
  static bool get isConfigured => isLocal || functionKey.isNotEmpty;
}
