/// Settings for the OpenRouteService (ORS) maps, search and routing APIs.
///
/// The API key is read from a build-time setting so it never has to be saved
/// in the source code or pushed to GitHub.
///
/// Recommended: create a file `env.json` in the project root (and add it to
/// .gitignore):
///
///   {
///     "ORS_API_KEY": "your-openrouteservice-key",
///     "API_URL": "http://192.168.1.5:8000/detect"
///   }
///
/// Then run the app with:
///
///   flutter run --dart-define-from-file=env.json
///
/// Or pass the key directly:
///
///   flutter run --dart-define=ORS_API_KEY=your-key
class NavigationConfig {
  NavigationConfig._();

  static const String _placeholder = 'eyJvcmciOiI1YjNjZTM1OTc4NTExMTAwMDFjZjYyNDgiLCJpZCI6IjZlNjMyYjkyZmU2MjM5NTBiOThiNGVlYmUwMjVkMDMzY2ZiMTk4NDc0ODdkOGIzMzE1ZTMyNzE0IiwiaCI6Im11cm11cjY0In0=';

  /// OpenRouteService API key. Get one free at openrouteservice.org.
  /// The placeholder below is only a fallback for quick local tests.
  static const String apiKey = String.fromEnvironment(
    'eyJvcmciOiI1YjNjZTM1OTc4NTExMTAwMDFjZjYyNDgiLCJpZCI6IjZlNjMyYjkyZmU2MjM5NTBiOThiNGVlYmUwMjVkMDMzY2ZiMTk4NDc0ODdkOGIzMzE1ZTMyNzE0IiwiaCI6Im11cm11cjY0In0=',
    defaultValue: _placeholder,
  );

  /// False until a real key has been provided.
  static bool get hasApiKey => apiKey.isNotEmpty && apiKey != _placeholder;

  // ── endpoints ──────────────────────────────────────────────

  static const String baseUrl = 'https://api.openrouteservice.org/v2';

  static const String geocodingUrl =
      'https://api.openrouteservice.org/geocode/search';

  static const String autocompleteUrl =
      'https://api.openrouteservice.org/geocode/autocomplete';
}