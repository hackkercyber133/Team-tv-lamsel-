import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

Future<void> initFirebase() => Firebase.initializeApp(
    options: const FirebaseOptions(
        apiKey: 'AIzaSyCXe-Q0E5Yo5qQTHR6434wRvQ28aSmikik',
        appId: '1:205048268147:android:86930905c0af55d228b106',
        messagingSenderId: '205048268147',
        projectId: 'team-tv-lamsel',
        databaseURL:
            'https://team-tv-lamsel-default-rtdb.asia-southeast1.firebasedatabase.app'));

DatabaseReference get db => FirebaseDatabase.instance.ref();
String get uid => FirebaseAuth.instance.currentUser!.uid;

class Tracker {
  static StreamSubscription<Position>? _sub;
  static int _run = 0;
  static String _temp = '-', _hum = '-';
  static DateTime? _weatherAt;
  static Position? _last, _placeAt;
  static String _place = '-';

  static Future<void> start(String name, void Function(String) onError) async {
    await stop();
    final run = ++_run;
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw 'Aktifkan GPS dulu.';
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) {
      throw 'Izin lokasi ditolak.';
    }
    if (run != _run) return;
    await db.child('team/$uid').onDisconnect().update({'active': false});
    _sub = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
      accuracy: LocationAccuracy.best,
      intervalDuration: const Duration(seconds: 3),
    )).listen((pos) => _send(name, pos, run),
        onError: (e) => onError('$e'));
  }

  static Future<void> _fetchWeather(Position pos) async {
    try {
      final r = await http
          .get(Uri.parse('https://api.open-meteo.com/v1/forecast'
              '?latitude=${pos.latitude}&longitude=${pos.longitude}'
              '&current=temperature_2m,relative_humidity_2m'))
          .timeout(const Duration(seconds: 8));
      final c = jsonDecode(r.body)['current'];
      _temp = '${(c['temperature_2m'] as num).round()}';
      _hum = '${c['relative_humidity_2m']}';
    } catch (_) {
      // gagal: coba lagi sekitar 1 menit lagi
      _weatherAt = DateTime.now().subtract(const Duration(minutes: 9));
    }
  }

  static Future<void> _send(String name, Position pos, int run) async {
    // cuaca diambil di latar belakang supaya tidak menahan kiriman lokasi
    if (_weatherAt == null ||
        DateTime.now().difference(_weatherAt!).inMinutes >= 10) {
      _weatherAt = DateTime.now();
      _fetchWeather(pos);
    }
    // nama jalan hanya dicari ulang jika sudah pindah > 100 m
    if (_placeAt == null ||
        Geolocator.distanceBetween(_placeAt!.latitude, _placeAt!.longitude,
                pos.latitude, pos.longitude) >
            100) {
      _placeAt = pos;
      _place = '${pos.latitude.toStringAsFixed(4)}, '
          '${pos.longitude.toStringAsFixed(4)}';
      try {
        final m = await placemarkFromCoordinates(pos.latitude, pos.longitude);
        _place = '${m.first.street}, ${m.first.subAdministrativeArea}';
      } catch (_) {}
    }
    var battery = 0;
    try {
      battery = await Battery().batteryLevel;
    } catch (_) {}
    if (run != _run) return;
    final speed = pos.speed < 0.5 ? 0.0 : pos.speed; // m/detik
    await db.child('team/$uid').update({
      'name': name,
      'place': _place,
      'battery': battery,
      'temp': _temp,
      'hum': _hum,
      'lat': pos.latitude,
      'lng': pos.longitude,
      'speed': double.parse(speed.toStringAsFixed(1)),
      'moving': speed > 0.7,
      'active': true,
      'at': ServerValue.timestamp,
    });
    if (_last == null ||
        Geolocator.distanceBetween(_last!.latitude, _last!.longitude,
                pos.latitude, pos.longitude) >
            10) {
      _last = pos;
      await db
          .child('history/$uid/${DateTime.now().toString().substring(0, 10)}')
          .push()
          .set({'lat': pos.latitude, 'lng': pos.longitude});
    }
  }

  static Future<void> stop() async {
    _run++;
    final s = _sub;
    _sub = null;
    _last = null;
    _placeAt = null;
    await s?.cancel();
    if (s != null) await db.child('team/$uid').update({'active': false});
  }

  static bool get running => _sub != null;
}

/// Titik masuk layanan latar belakang. Berjalan di isolate terpisah sebagai
/// foreground service, sehingga tetap hidup walau aplikasi di-swipe.
@pragma('vm:entry-point')
Future<void> onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  try {
    await initFirebase();
  } catch (_) {}
  final user = await FirebaseAuth.instance.authStateChanges().first;
  if (user == null) {
    service.invoke('error', {'msg': 'Belum masuk ke tim.'});
    service.stopSelf();
    return;
  }
  service.on('stop').listen((_) async {
    await Tracker.stop();
    service.stopSelf();
  });
  try {
    await Tracker.start(user.displayName ?? 'Anggota',
        (m) => service.invoke('error', {'msg': m}));
  } catch (e) {
    service.invoke('error', {'msg': '$e'});
    service.stopSelf();
  }
}

/// Pengendali layanan dari sisi aplikasi (UI).
class BgService {
  static final _s = FlutterBackgroundService();

  static Future<void> init() => _s.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: onStart,
          autoStart: false,
          autoStartOnBoot: false,
          isForegroundMode: true,
          initialNotificationTitle: 'TEAM TV LAMSEL',
          initialNotificationContent: 'Lokasi Anda sedang dibagikan ke tim',
          foregroundServiceNotificationId: 7421,
        ),
        iosConfiguration: IosConfiguration(autoStart: false),
      );

  static Future<bool> get running => _s.isRunning();

  static Stream<String> get errors =>
      _s.on('error').map((e) => '${e?['msg']}');

  static Future<void> start() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw 'Aktifkan GPS dulu.';
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) {
      throw 'Izin lokasi ditolak.';
    }
    if (!await _s.isRunning()) await _s.startService();
  }

  static Future<void> stop() async {
    if (await _s.isRunning()) _s.invoke('stop');
    try {
      await db.child('team/$uid').update({'active': false});
    } catch (_) {}
  }
}
