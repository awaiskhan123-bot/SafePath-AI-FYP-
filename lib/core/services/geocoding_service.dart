import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config/navigation_config.dart';

/// A place returned by the search.
class PlaceResult {
  const PlaceResult({
    required this.name,
    required this.address,
    required this.location,
    required this.distanceFromUser,
  });

  final String name;
  final String address;
  final LatLng location;

  /// Straight-line distance from the user, in metres.
  final double distanceFromUser;

  @override
  bool operator ==(Object other) =>
      other is PlaceResult &&
          other.name == name &&
          other.location == location;

  @override
  int get hashCode => Object.hash(name, location);
}

/// Error with a readable message. `toString()` returns only the message.
class GeocodingException implements Exception {
  const GeocodingException(this.message);
  final String message;

  @override
  String toString() => message;
}

class _CacheEntry {
  _CacheEntry(this.results) : time = DateTime.now();
  final List<PlaceResult> results;
  final DateTime time;
}

/// Searches for places near the user (OpenRouteService / Pelias autocomplete).
class GeocodingService {
  GeocodingService({
    http.Client? client,
    this.maxDistanceMeters = 20000,
    this.maxResults = 10,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  /// Places further than this from the user are hidden.
  final double maxDistanceMeters;
  final int maxResults;

  static const Duration _timeout = Duration(seconds: 10);
  static const Duration _cacheTtl = Duration(minutes: 10);
  static const int _cacheLimit = 30;

  final Map<String, _CacheEntry> _cache = {};

  Future<List<PlaceResult>> searchPlaces({
    required String query,
    required LatLng focusPoint,
  }) async {
    final text = query.trim();
    if (text.length < 3) return [];

    // Same search again within 10 minutes -> no network call.
    final key = _cacheKey(text, focusPoint);
    final cached = _cache[key];
    if (cached != null && DateTime.now().difference(cached.time) < _cacheTtl) {
      return cached.results;
    }

    if (!NavigationConfig.hasApiKey) {
      throw const GeocodingException(
        'The OpenRouteService API key is missing. Run the app with '
            '--dart-define=ORS_API_KEY=your-key.',
      );
    }

    final uri = Uri.parse(NavigationConfig.autocompleteUrl).replace(
      queryParameters: {
        'api_key': NavigationConfig.apiKey,
        'text': text,
        'size': '15',
        'boundary.country': 'PAK',
        'focus.point.lon': focusPoint.longitude.toString(),
        'focus.point.lat': focusPoint.latitude.toString(),
      },
    );

    final http.Response response;
    try {
      response = await _client
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(_timeout);
    } on TimeoutException {
      throw const GeocodingException(
        'The search took too long. Please check your internet connection.',
      );
    } catch (error) {
      debugPrint('Search request failed: $error');
      throw GeocodingException(
        kIsWeb
            ? 'Could not reach the search service. In Chrome this is usually '
            'a wrong API key or a blocked request (CORS). Test on an '
            'Android emulator or phone.'
            : 'Could not reach the search service. Please check your '
            'internet connection.',
      );
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const GeocodingException(
        'The search service rejected the API key.',
      );
    }
    if (response.statusCode == 429) {
      throw const GeocodingException(
        'Too many searches. Please wait a moment and try again.',
      );
    }
    if (response.statusCode != 200) {
      throw GeocodingException(
        'Location search failed (error ${response.statusCode}).',
      );
    }

    final results = _parse(response, focusPoint);
    _store(key, results);
    return results;
  }

  List<PlaceResult> _parse(http.Response response, LatLng focusPoint) {
    // utf8.decode keeps Urdu and accented place names intact.
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final features = decoded is Map ? decoded['features'] : null;
    if (features is! List) return [];

    final seen = <String>{};
    final results = <PlaceResult>[];

    for (final feature in features) {
      try {
        final properties = feature['properties'] as Map<String, dynamic>;
        final coords = feature['geometry']['coordinates'] as List;
        final location = LatLng(
          (coords[1] as num).toDouble(),
          (coords[0] as num).toDouble(),
        );

        final distance = Geolocator.distanceBetween(
          focusPoint.latitude,
          focusPoint.longitude,
          location.latitude,
          location.longitude,
        );
        if (distance > maxDistanceMeters) continue;

        final label = (properties['label'] ?? 'Unknown place').toString();
        final rawName = properties['name']?.toString().trim();
        final name = (rawName == null || rawName.isEmpty) ? label : rawName;

        // Skip duplicates (same label at practically the same spot).
        final id = '${label.toLowerCase()}|'
            '${location.latitude.toStringAsFixed(4)}|'
            '${location.longitude.toStringAsFixed(4)}';
        if (!seen.add(id)) continue;

        results.add(PlaceResult(
          name: name,
          address: label,
          location: location,
          distanceFromUser: distance,
        ));
      } catch (_) {
        continue; // skip malformed entries instead of failing the search
      }
    }

    // Closest places first.
    results.sort((a, b) => a.distanceFromUser.compareTo(b.distanceFromUser));
    return results.take(maxResults).toList();
  }

  String _cacheKey(String text, LatLng p) =>
      '${text.toLowerCase()}|${p.latitude.toStringAsFixed(2)}|'
          '${p.longitude.toStringAsFixed(2)}';

  void _store(String key, List<PlaceResult> results) {
    _cache.remove(key);
    _cache[key] = _CacheEntry(results);
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }

  void clearCache() => _cache.clear();

  void dispose() {
    if (_ownsClient) _client.close();
  }
}