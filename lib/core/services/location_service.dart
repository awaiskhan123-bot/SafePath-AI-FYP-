import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Why a location request failed.
enum LocationIssue {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  timeout,
  unknown,
}

/// Error with a clear, user-friendly message.
/// `toString()` returns only the message, so it can be shown directly.
class LocationException implements Exception {
  const LocationException(this.issue, this.message);

  final LocationIssue issue;
  final String message;

  @override
  String toString() => message;
}

/// GPS access for the whole app.
class LocationService {
  static const Duration _fixTimeout = Duration(seconds: 20);

  /// Fixes less accurate than this (metres) are considered unreliable.
  static const double goodAccuracyMeters = 50;

  static bool isGoodFix(Position p) => p.accuracy <= goodAccuracyMeters;

  // ── permissions ────────────────────────────────────────────

  /// Makes sure GPS is on and permission is granted. Throws a
  /// [LocationException] with a readable message if not.
  Future<void> ensureReady() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(
        LocationIssue.serviceDisabled,
        'Location services are turned off. Please turn on GPS and try again.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      throw const LocationException(
        LocationIssue.permissionDenied,
        'Location permission was denied. Please allow it to use navigation.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        LocationIssue.permissionDeniedForever,
        'Location permission is blocked. Please allow it in your phone '
            'settings.',
      );
    }
  }

  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  // ── one-time position ──────────────────────────────────────

  /// Current position. If GPS is slow, falls back to the last known position.
  Future<Position> getCurrentLocation() async {
    await ensureReady();

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: _settings(timeLimit: _fixTimeout),
      );
    } on TimeoutException {
      final last = await _lastKnown();
      if (last != null) return last;
      throw const LocationException(
        LocationIssue.timeout,
        'Could not get a GPS signal. Please move to an open area and try again.',
      );
    } on LocationServiceDisabledException {
      throw const LocationException(
        LocationIssue.serviceDisabled,
        'Location services are turned off. Please turn on GPS and try again.',
      );
    } on PermissionDeniedException {
      throw const LocationException(
        LocationIssue.permissionDenied,
        'Location permission was denied. Please allow it to use navigation.',
      );
    }
  }

  Future<Position?> _lastKnown() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null; // not supported on this platform
    }
  }

  // ── live updates ───────────────────────────────────────────

  /// Continuous position updates (every ~3 m of movement).
  ///
  /// Set [background] to true to keep updates running when the screen is
  /// locked. On Android this shows a notification and needs the
  /// FOREGROUND_SERVICE and FOREGROUND_SERVICE_LOCATION permissions in
  /// AndroidManifest.xml. On iOS it needs the "location" background mode.
  Stream<Position> getLocationStream({bool background = false}) {
    return Geolocator.getPositionStream(
      locationSettings: _settings(distanceFilter: 3, background: background),
    );
  }

  // ── platform settings ──────────────────────────────────────

  LocationSettings _settings({
    int distanceFilter = 0,
    Duration? timeLimit,
    bool background = false,
  }) {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceFilter,
          timeLimit: timeLimit,
          intervalDuration: const Duration(seconds: 1),
          foregroundNotificationConfig: background
              ? const ForegroundNotificationConfig(
            notificationTitle: 'SafePath AI',
            notificationText: 'Navigation is active',
            enableWakeLock: true,
          )
              : null,
        );
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return AppleSettings(
          accuracy: LocationAccuracy.high,
          activityType: ActivityType.fitness,
          distanceFilter: distanceFilter,
          timeLimit: timeLimit,
          pauseLocationUpdatesAutomatically: false,
          showBackgroundLocationIndicator: background,
          allowBackgroundLocationUpdates: background,
        );
      default:
        return LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceFilter,
          timeLimit: timeLimit,
        );
    }
  }
}