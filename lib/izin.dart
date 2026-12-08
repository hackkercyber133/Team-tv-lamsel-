import 'package:permission_handler/permission_handler.dart';

/// Minta semua izin saat aplikasi dibuka, satu per satu berurutan.
Future<void> askPermissions() async {
  try {
    final loc = await Permission.locationWhenInUse.request();
    await Permission.notification.request();
    // "Izinkan sepanjang waktu" agar lokasi tetap terkirim di latar belakang
    if (loc.isGranted && !await Permission.locationAlways.isGranted) {
      await Permission.locationAlways.request();
    }
    if (!await Permission.ignoreBatteryOptimizations.isGranted) {
      await Permission.ignoreBatteryOptimizations.request();
    }
  } catch (_) {}
}
