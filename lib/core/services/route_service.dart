import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config/navigation_config.dart';

/// Error with a readable message. `toString()` returns only the message.
class RouteException implements Exception {
  const RouteException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// One turn-by-turn instruction.
class NavigationStep {
  const NavigationStep({
    required this.instruction,
    required this.distance,
    required this.duration,
    required this.type,
    this.name = '',
    this.startIndex = 0,
    this.endIndex = 0,
  });

  /// Text such as "Turn left onto Main Road".
  final String instruction;

  /// Length of this step in metres.
  final double distance;

  /// Time for this step in seconds.
  final double duration;

  /// OpenRouteService manoeuvre type (0 = left, 1 = right, 11 = depart,
  /// 10 = arrive, ...).
  final int type;

  /// Street name ("" when unnamed).
  final String name;

  /// Indexes into [RouteResult.points] where this step starts and ends.
  final int startIndex;
  final int endIndex;

  factory NavigationStep.fromJson(Map<String, dynamic> json) {
    final wayPoints = json['way_points'];
    final rawName = json['name']?.toString().trim() ?? '';
    final instruction = json['instruction']?.toString().trim() ?? '';

    return NavigationStep(
      instruction: instruction.isEmpty ? 'Continue ahead' : instruction,
      distance: (json['distance'] as num?)?.toDouble() ?? 0,
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      type: (json['type'] as num?)?.toInt() ?? 0,
      name: rawName == '-' ? '' : rawName,
      startIndex: wayPoints is List && wayPoints.isNotEmpty
          ? (wayPoints[0] as num).toInt()
          : 0,
      endIndex: wayPoints is List && wayPoints.length > 1
          ? (wayPoints[1] as num).toInt()
          : 0,
    );
  }
}

/// A walking route: the line to draw plus the spoken steps.
class RouteResult {
  const RouteResult({
    required this.points,
    required this.distance,
    required this.duration,
    required this.steps,
  });

  final List<LatLng> points;

  /// Total length in metres.
  final double distance;

  /// Total time in seconds.
  final double duration;

  final List<NavigationStep> steps;

  factory RouteResult.fromJson(Map<String, dynamic> json) {
    final features = json['features'];
    if (features is! List || features.isEmpty) {
      throw const RouteException('No walking route was found.');
    }

    final feature = features.first as Map<String, dynamic>;
    final geometry = feature['geometry'] as Map<String, dynamic>?;
    final properties =
        feature['properties'] as Map<String, dynamic>? ?? const {};
    final summary = properties['summary'] as Map<String, dynamic>? ?? const {};
    final segments = properties['segments'] as List? ?? const [];
    final coordinates = geometry?['coordinates'] as List? ?? const [];

    final points = <LatLng>[
      for (final c in coordinates)
        if (c is List && c.length >= 2)
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
    ];
    if (points.length < 2) {
      throw const RouteException('The route has no usable path.');
    }

    final steps = <NavigationStep>[];
    for (final segment in segments) {
      final list = (segment as Map<String, dynamic>)['steps'] as List? ?? [];
      for (final step in list) {
        steps.add(NavigationStep.fromJson(step as Map<String, dynamic>));
      }
    }

    final distance =
        (summary['distance'] as num?)?.toDouble() ?? _pathLength(points);
    final duration =
        (summary['duration'] as num?)?.toDouble() ?? distance / 1.3;

    // Guarantee at least one step so guidance always has something to say.
    if (steps.isEmpty) {
      steps.add(NavigationStep(
        instruction: 'Follow the route',
        distance: distance,
        duration: duration,
        type: 0,
        endIndex: points.length - 1,
      ));
    }

    return RouteResult(
      points: points,
      distance: distance,
      duration: duration,
      steps: steps,
    );
  }

  static double _pathLength(List<LatLng> pts) {
    const calc = Distance();
    var total = 0.0;
    for (var i = 1; i < pts.length; i++) {
      total += calc.as(LengthUnit.Meter, pts[i - 1], pts[i]);
    }
    return total;
  }
}

/// Requests walking routes from OpenRouteService.
class RouteService {
  RouteService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  static const Duration _timeout = Duration(seconds: 25);

  /// Walking route from [start] to [destination].
  Future<RouteResult> getWalkingRoute({
    required LatLng start,
    required LatLng destination,
  }) async {
    const calc = Distance();
    if (calc.as(LengthUnit.Meter, start, destination) < 15) {
      throw const RouteException('You are already at this place.');
    }

    if (!NavigationConfig.hasApiKey) {
      throw const RouteException(
        'The OpenRouteService API key is missing. Run the app with '
            '--dart-define=ORS_API_KEY=your-key.',
      );
    }

    final uri = Uri.parse(
      '${NavigationConfig.baseUrl}/directions/foot-walking/geojson',
    );

    final http.Response response;
    try {
      response = await _client
          .post(
        uri,
        headers: {
          'Authorization': NavigationConfig.apiKey,
          'Content-Type': 'application/json',
          'Accept': 'application/json, application/geo+json',
        },
        body: jsonEncode({
          'coordinates': [
            [start.longitude, start.latitude],
            [destination.longitude, destination.latitude],
          ],
          'instructions': true,
          'instructions_format': 'text',
          'language': 'en',
          // Snap points up to 1 km to the nearest walkable path
          // (default is only 350 m, which often fails).
          'radiuses': [1000, 1000],
        }),
      )
          .timeout(_timeout);
    } on TimeoutException {
      throw const RouteException(
        'Finding the route took too long. Please check your internet '
            'connection.',
      );
    } catch (error) {
      debugPrint('Route request failed: $error');
      throw RouteException(
        kIsWeb
            ? 'Could not reach the route service. In Chrome this is usually '
            'a wrong API key or a blocked request (CORS). Test on an '
            'Android emulator or phone.'
            : 'Could not reach the route service. Please check your '
            'internet connection.',
      );
    }

    if (response.statusCode != 200) {
      throw RouteException(_friendlyError(response));
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const RouteException('The route service sent an unexpected reply.');
    }
    return RouteResult.fromJson(decoded);
  }

  String _friendlyError(http.Response response) {
    int? code;
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final error = body is Map ? body['error'] : null;
      if (error is Map) code = (error['code'] as num?)?.toInt();
    } catch (_) {}

    // OpenRouteService error codes.
    if (code == 2010) {
      return 'No walkable path was found near your location or the '
          'destination.';
    }
    if (code == 2004) {
      return 'This destination is too far for walking directions.';
    }

    switch (response.statusCode) {
      case 401:
      case 403:
        return 'The route service rejected the API key.';
      case 404:
        return 'No walking route was found.';
      case 429:
        return 'Too many route requests. Please wait a moment and try again.';
      default:
        if (response.statusCode >= 500) {
          return 'The route service is unavailable right now. Please try '
              'again soon.';
        }
        return 'Route error (code ${response.statusCode}).';
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}