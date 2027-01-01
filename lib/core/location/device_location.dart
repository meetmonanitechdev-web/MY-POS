import 'dart:async';
import 'package:geolocator/geolocator.dart';
import '../api/live_restro_api.dart' show ApiException;

/// Where this device is, for staff who may log in only at the restaurant. Throws with what the user has to do.
Future<({double latitude, double longitude})> devicePosition() async {
  const rule = 'You may log in only at the restaurant.';
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const ApiException(403, '$rule Turn on the location of this device.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw const ApiException(403,
        '$rule Allow this app to use the location in the settings of this device.');
  }
  try {
    final here = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(timeLimit: Duration(seconds: 15)),
    );
    return (latitude: here.latitude, longitude: here.longitude);
  } on TimeoutException {
    throw const ApiException(403,
        '$rule The location of this device was not found. Go near a window and try again.');
  }
}
