// Getting the device's location from an action: the helper the editor
// writes into the app as `lib/backend/app_location.dart` when the "Pegar a
// localização" block is used. Uses the `geolocator` package.

const appLocationFile = 'lib/backend/app_location.dart';

/// The helper for a project: in a FlutterFlow project it also gives
/// FlutterFlow's `LatLng` (`currentLatLng()`), which its maps use.
String appLocationSource({required bool flutterFlow}) =>
    '''
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
${flutterFlow ? "\nimport '/flutter_flow/lat_lng.dart';\n" : ''}
export 'package:geolocator/geolocator.dart' show Position;${flutterFlow ? "\nexport '/flutter_flow/lat_lng.dart' show LatLng;" : ''}

/// The device's location (written by Flutteryx).
class AppLocation {
  /// Where the device is now (latitude, longitude, accuracy in meters…), or
  /// null when the location is off, the permission was refused or it
  /// failed. Asks for the permission the first time.
  static Future<Position?> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } catch (e) {
      debugPrint('AppLocation.current: \$e');
      return null;
    }
  }
${flutterFlow ? '''
  /// [current] as FlutterFlow's LatLng (null in the same cases).
  static Future<LatLng?> currentLatLng() async {
    final p = await current();
    return p == null ? null : LatLng(p.latitude, p.longitude);
  }
''' : ''}}
''';
