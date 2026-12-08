import 'dart:math';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'admin.dart';
import 'izin.dart';
import 'live.dart';
import 'map.dart';

const navy = Color(0xFF0F2A44);
const amber = Color(0xFFFFB000);
const red = Color(0xFFD7263D);
const green = Color(0xFF138A5E);
const paper = Color(0xFFF3F5F7);
const developer = 'Muhammad Ady Afriansyah';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initFirebase();
  await BgService.init();
  final name = FirebaseAuth.instance.currentUser?.displayName;
  runApp(MaterialApp(
      title: 'TEAM TV LAMSEL',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: navy),
        scaffoldBackgroundColor: paper,
        appBarTheme: const AppBarTheme(
            backgroundColor: navy, foregroundColor: Colors.white),
      ),
      home: name == null ? const LoginPage() : HomePage(user: name),
    ));
}

class Member {
  final String id, name, place, temp, humidity;
  final int battery;
  final bool moving, sos;
  final double lat, lng, speed;
  Member(this.id, Map v)
      : name = '${v['name']}',
        place = '${v['place']}',
        temp = '${v['temp']}',
        humidity = '${v['hum']}',
        battery = v['battery'] ?? 0,
        moving = v['moving'] == true,
        sos = v['sos'] == true,
        speed = (v['speed'] ?? 0) * 1.0,
        lat = (v['lat'] ?? 0) * 1.0,
        lng = (v['lng'] ?? 0) * 1.0;
}

List<Member> team = [];

class TvStripe extends StatelessWidget {
  const TvStripe({super.key});
  @override
  Widget build(BuildContext context) => Row(
        children: [Colors.white, amber, Colors.cyan, green, red, Colors.blue]
            .map((c) => Expanded(child: Container(height: 4, color: c)))
            .toList(),
      );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginState();
}

class _LoginState extends State<LoginPage> {
  final name = TextEditingController();

  Future<void> enter() async {
    final n = name.text.trim();
    if (n.isEmpty) return;
    try {
      final c = await FirebaseAuth.instance.signInAnonymously();
      await c.user!.updateDisplayName(n);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal masuk: $e')));
      }
      return;
    }
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => HomePage(user: n)));
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: navy,
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(28), children: [
            const SizedBox(height: 90),
            const Text('TEAM TV\nLAMSEL',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 48,
                    height: 1,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 16),
            const TvStripe(),
            const SizedBox(height: 40),
            TextField(
              controller: name,
              onSubmitted: (_) => enter(),
              decoration: const InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  hintText: 'Nama pengguna, mis. Apri'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: enter,
              style: FilledButton.styleFrom(
                  backgroundColor: amber,
                  foregroundColor: navy,
                  padding: const EdgeInsets.all(16)),
              child: const Text('Masuk ke tim'),
            ),
            const SizedBox(height: 120),
            const Text('Dikembangkan oleh $developer',
                style: TextStyle(color: Colors.white70)),
          ]),
        ),
      );
}

class HomePage extends StatefulWidget {
  final String user;
  const HomePage({super.key, required this.user});
  @override
  State<HomePage> createState() => _HomeState();
}

class _HomeState extends State<HomePage> {
  bool onDuty = false;
  bool isAdmin = false;
  StreamSubscription? sub, errSub;

  void say(String t) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    }
  }

  Future<void> duty(bool v) async {
    setState(() => onDuty = v);
    try {
      v ? await BgService.start() : await BgService.stop();
    } catch (e) {
      if (mounted) setState(() => onDuty = false);
      say('$e');
    }
  }

  @override
  void initState() {
    super.initState();
    sub = db.child('team').onValue.listen((e) {
      setState(() => team = [
            for (final c in e.snapshot.children)
              if ((c.value as Map)['name'] != null &&
                  ((c.value as Map)['active'] == true ||
                      (c.value as Map)['sos'] == true))
                Member(c.key!, c.value as Map)
          ]);
    }, onError: (e) => say('Database: $e'));
    errSub = BgService.errors.listen((m) {
      if (mounted) setState(() => onDuty = false);
      say(m);
    });
    askPermissions().then((_) async {
      if (await BgService.running) {
        if (mounted) setState(() => onDuty = true); // layanan sudah jalan
      } else {
        await duty(true);
      }
    });
    AdminAuth.isAdmin().then((v) {
      if (mounted) setState(() => isAdmin = v);
    });
  }

  Future<void> adminEntry() async {
    Navigator.pop(context); // tutup menu
    if (!isAdmin) {
      final ok = await showDialog<bool>(
          context: context, builder: (_) => const AdminLoginDialog());
      if (ok != true || !mounted) return;
      setState(() => isAdmin = true);
    }
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const AdminPage()));
    final still = await AdminAuth.isAdmin(); // bisa saja sudah logout
    if (mounted) setState(() => isAdmin = still);
  }

  @override
  void dispose() {
    sub?.cancel();
    errSub?.cancel();
    super.dispose();
  }
  String query = '';
  String filter = 'Semua';

  List<Member> get shown => team.where((m) {
        if (m.id == uid) return false; // sembunyikan diri sendiri
        if (!m.name.toLowerCase().contains(query.toLowerCase())) return false;
        if (filter == 'Bergerak') return m.moving;
        if (filter == 'Baterai lemah') return m.battery <= 20;
        return true;
      }).toList();

  void open(Widget page) {
    Navigator.pop(context); // tutup menu
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  Widget menu(IconData icon, String label, VoidCallback onTap) =>
      ListTile(leading: Icon(icon), title: Text(label), onTap: onTap);

  Future<void> sos(bool v) async {
    if (v && !onDuty) {
      say('SOS tidak terkirim. Aktifkan status bertugas atau hubungi 112.');
      return;
    }
    try {
      await db
          .child('team/$uid')
          .update({'sos': v}).timeout(const Duration(seconds: 8));
      say(v ? 'SOS tampil di aplikasi tim. Tetap hubungi 112.' : 'SOS dimatikan');
    } catch (_) {
      say('SOS belum terkirim. Hubungi 112 atau telepon rekan.');
    }
  }

  void detail(Member m) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(m.name,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w800)),
              subtitle: Text(m.place)),
          ListTile(
              leading: const Icon(Icons.map),
              title: const Text('Lihat peta satelit dan rute'),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => MapPage(focus: m)))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('TEAM TV LAMSEL',
              style: TextStyle(fontWeight: FontWeight.w900)),
          bottom: const PreferredSize(
              preferredSize: Size.fromHeight(4), child: TvStripe()),
          // endDrawer otomatis memunculkan garis tiga di kanan atas
        ),
        endDrawer: Drawer(
          child: ListView(padding: EdgeInsets.zero, children: [
            DrawerHeader(
              decoration: const BoxDecoration(color: navy),
              child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(widget.user,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 24))),
            ),
            menu(Icons.radar, 'Radar tim', () => open(const RadarPage())),
            menu(Icons.directions_walk, 'Sedang bergerak', () {
              setState(() => filter = 'Bergerak');
              Navigator.pop(context);
            }),
            menu(Icons.battery_alert, 'Peringatan baterai', () {
              setState(() => filter = 'Baterai lemah');
              Navigator.pop(context);
            }),
            menu(Icons.sos, 'SOS darurat', () {
              Navigator.pop(context);
              sos(true);
            }),
            menu(Icons.check_circle, 'Matikan SOS saya', () {
              Navigator.pop(context);
              sos(false);
            }),
            menu(Icons.admin_panel_settings,
                isAdmin ? 'Panel admin' : 'Login admin', adminEntry),
            menu(Icons.info_outline, 'Tentang aplikasi', () {
              Navigator.pop(context);
              showAboutDialog(
                  context: context,
                  applicationName: 'TEAM TV LAMSEL',
                  applicationVersion: '1.0.0',
                  children: const [Text('Developer: $developer')]);
            }),
          ]),
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SwitchListTile(
            tileColor: Colors.white,
            activeColor: green,
            title: Text(onDuty ? 'Anda sedang bertugas' : 'Anda tidak bertugas'),
            subtitle: Text(
                onDuty ? 'Lokasi dibagikan ke tim' : 'Lokasi disembunyikan'),
            value: onDuty,
            onChanged: duty,
          ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Cari anggota',
                filled: true,
                fillColor: Colors.white),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final f in ['Semua', 'Bergerak', 'Baterai lemah'])
              ChoiceChip(
                  label: Text(f),
                  selected: filter == f,
                  onSelected: (_) => setState(() => filter = f)),
          ]),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            const Padding(
                padding: EdgeInsets.all(32),
                child: Text('Tidak ada anggota yang cocok.')),
          for (final m in shown) card(m),
        ]),
      );

  Widget stat(IconData i, String v, [Color c = navy]) => Row(children: [
        Icon(i, size: 18, color: c),
        const SizedBox(width: 4),
        Text(v, style: TextStyle(color: c, fontWeight: FontWeight.w700)),
      ]);

  Widget card(Member m) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: Colors.white,
          shape: Border(
              left: BorderSide(color: m.sos ? red : (m.moving ? green : amber), width: 6)),
          child: InkWell(
            onTap: () => detail(m),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(m.name,
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w800))),
                      Text(
                          m.sos
                              ? 'SOS DARURAT'
                              : (m.moving
                                  ? 'Bergerak · ${(m.speed * 3.6).round()} km/j'
                                  : 'Diam'),
                          style: TextStyle(color: m.sos ? red : navy)),
                    ]),
                    Text(m.place),
                    const SizedBox(height: 12),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          stat(Icons.battery_std, '${m.battery}%',
                              m.battery <= 20 ? red : navy),
                          stat(Icons.thermostat, '${m.temp}°C'),
                          stat(Icons.water_drop, '${m.humidity}%'),
                        ]),
                  ]),
            ),
          ),
        ),
      );
}

class RadarPage extends StatelessWidget {
  const RadarPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: navy,
        appBar: AppBar(title: const Text('Radar tim')),
        body: Center(
          child: AspectRatio(
              aspectRatio: 1, child: CustomPaint(painter: RadarPainter())),
        ),
      );
}

class RadarPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = min(size.width, size.height) / 2 - 16;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white24;
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(center, r * i / 3, ring);
    }
    if (team.isEmpty) return;
    final lat = team.fold(0.0, (a, m) => a + m.lat) / team.length;
    final lng = team.fold(0.0, (a, m) => a + m.lng) / team.length;
    var span = .001;
    for (final m in team) {
      span = max(span, Offset(m.lng - lng, m.lat - lat).distance);
    }
    for (final m in team) {
      final p = center + Offset(m.lng - lng, lat - m.lat) * (r / span);
      canvas.drawCircle(p, 8, Paint()..color = amber);
      final label = TextPainter(
          text: TextSpan(
              text: m.name, style: const TextStyle(color: Colors.white)),
          textDirection: TextDirection.ltr)
        ..layout();
      label.paint(canvas, p + const Offset(10, -8));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
