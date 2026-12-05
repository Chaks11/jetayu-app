/// Where the app finds the jetayu backend.
///
/// Values come from `--dart-define` at build/run time, so the function key
/// never lives in source code or Git. Run the app with:
///
///   flutter run -d windows --dart-define-from-file=dart_defines.json
///
/// where dart_defines.json (git-ignored) contains:
///
///   {
///     "JETAYU_FUNCTION_KEY": "your-function-key",
///     "FIREBASE_API_KEY": "your-firebase-web-api-key"
///   }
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

  /// Firebase Web API key, for sign-in. Not a secret (Firebase ships it
  /// inside every app); without it the app runs without sign-in, which only
  /// works against a backend with FIREBASE_PROJECT_ID unset.
  static const String firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');

  /// True when talking to `func start` on this machine or the emulator host.
  /// Local runs don't check function keys.
  static bool get isLocal {
    final host = Uri.parse(baseUrl).host;
    return host == 'localhost' || host == '127.0.0.1' || host == '10.0.2.2';
  }

  /// Whether the app has what it needs to call the backend.
  static bool get isConfigured => isLocal || functionKey.isNotEmpty;

  /// Private beta build: the app opens on sign-in, and only people on the
  /// backend's invite list (JETAYU_BETA_USERS) get in. Turn on with
  /// "JETAYU_PRIVATE_BETA": "true" in dart_defines.json.
  static const bool privateBeta = bool.fromEnvironment('JETAYU_PRIVATE_BETA');
}
