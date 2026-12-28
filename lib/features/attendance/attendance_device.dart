import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import 'attendance_repository.dart';
import 'capture_cleanup_stub.dart'
    if (dart.library.io) 'capture_cleanup_io.dart'
    as cleanup;

class AttendanceDevice {
  Future<GeoReading> locate() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const AttendanceProblem(
        'Location is turned off on this device. Enable it or ask your teacher for an alternative.',
      );
    }
    var access = await Geolocator.checkPermission();
    if (access == LocationPermission.denied) {
      access = await Geolocator.requestPermission();
    }
    if (access != LocationPermission.whileInUse &&
        access != LocationPermission.always) {
      throw const AttendanceProblem(
        'Location permission was not granted. You can still view this classroom.',
      );
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 18),
      ),
    );
    final reading = GeoReading(
      p.latitude,
      p.longitude,
      p.accuracy,
      p.timestamp,
    );
    if (!reading.usable) {
      throw const AttendanceProblem(
        'No fresh location fix. Try near a window or ask your teacher.',
      );
    }
    return reading;
  }

  Future<Uint8List?> photo() => _capture(CameraDevice.front);
  Future<Uint8List?> groupPhoto() => _capture(CameraDevice.rear);
  Future<Uint8List?> _capture(CameraDevice camera) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      throw const AttendanceProblem(
        'Camera capture requires the Android or iOS app. Ask your teacher for an alternative.',
      );
    }
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: camera,
      maxWidth: camera == CameraDevice.rear ? 1600 : 900,
      maxHeight: camera == CameraDevice.rear ? 1600 : 900,
      imageQuality: 75,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    try {
      if (await file.length() >
          (camera == CameraDevice.rear ? 2000000 : 700000)) {
        throw const AttendanceProblem(
          'The camera sample is too large. Retake it.',
        );
      }
      final data = await file.readAsBytes();
      if (data.length < 3 ||
          data[0] != 0xff ||
          data[1] != 0xd8 ||
          data[2] != 0xff) {
        throw const AttendanceProblem(
          'This capture was not a JPEG. Try another capture or use the web app.',
        );
      }
      return data;
    } finally {
      await cleanup.clearCameraCacheFile(file.path);
    }
  }
}
