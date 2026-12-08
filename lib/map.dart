import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'live.dart';
import 'main.dart';

// Key MapTiler. Bisa diganti lewat environment variable MAPTILER_KEY di Codemagic.
const _satelliteTiles =
    'https://api.maptiler.com/maps/hybrid/256/{z}/{x}/{y}.jpg?key=$mapTilerKey';
const _routeTiles =
    'https://api.maptiler.com/maps/streets-v2-dark/256/{z}/{x}/{y}.png?key=$mapTilerKey';

const mapTilerKey = String.fromEnvironment('MAPTILER_KEY',
    defaultValue: 'Vbl06vDU6RV3s9DNwFHZ');

class MapPage extends StatefulWidget {
  final Member focus;
  const MapPage({super.key, required this.focus});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage>
    with SingleTickerProviderStateMixin {
  final map = MapController();
  late final AnimationController anim;
  StreamSubscription<DatabaseEvent>? sub;

  late LatLng from, to;
  late final ValueNotifier<LatLng> cur; // posisi marker (bergerak mulus)
  late final ValueNotifier<double> kmh; // kecepatan km/jam
  bool follow = true; // kamera mengikuti orangnya
  bool routeMode = false; // false = satelit, true = peta jalan gelap (rute saja)
  bool ready = false;
  double zoom = 17;

  @override
  void initState() {
    super.initState();
    final start = LatLng(widget.focus.lat, widget.focus.lng);
    from = to = start;
    cur = ValueNotifier(start);
    kmh = ValueNotifier(widget.focus.speed * 3.6);
    // durasi animasi = jeda kiriman GPS (3 detik) supaya geraknya terus menerus
    anim = AnimationController(
        vsync: this, duration: const Duration(seconds: 3))
      ..addListener(tick);
    sub = db.child('team/${widget.focus.id}').onValue.listen(onData);
  }

  void tick() {
    final t = anim.value;
    final p = LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
    cur.value = p;
    if (follow && ready) map.move(p, zoom);
  }

  void onData(DatabaseEvent e) {
    final v = e.snapshot.value;
    if (v is! Map) return;
    final lat = (v['lat'] as num?)?.toDouble();
    final lng = (v['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;
    kmh.value = ((v['speed'] as num?)?.toDouble() ?? 0) * 3.6;
    final p = LatLng(lat, lng);
    if (p == to) return;
    from = cur.value;
    to = p;
    // lompatan jauh (> 500 m): langsung pindah, tidak perlu dianimasikan
    if (const Distance().as(LengthUnit.Meter, from, to) > 500) {
      from = to;
      cur.value = to;
      if (follow && ready) map.move(to, zoom);
      return;
    }
    anim.forward(from: 0);
  }

  @override
  void dispose() {
    sub?.cancel();
    anim.dispose();
    cur.dispose();
    kmh.dispose();
    map.dispose();
    super.dispose();
  }

  Widget label(String text, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(4)),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 11)),
      );

  // marker bulat ala peta WhatsApp, titiknya tepat di tengah lingkaran
  Widget avatar(String name, Color ring, {String? sub}) => Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned(
            bottom: 44,
            left: -80,
            right: -80,
            child: Center(
                child: label(sub == null ? name : '$name · $sub', Colors.black87)),
          ),
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: navy,
                shape: BoxShape.circle,
                border: Border.all(color: ring, width: 3)),
            child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final day = DateTime.now().toString().substring(0, 10);
    final focus = widget.focus;
    return Scaffold(
      appBar: AppBar(title: Text('Rute ${focus.name} hari ini')),
      floatingActionButton: FloatingActionButton(
        backgroundColor: follow ? green : Colors.white,
        foregroundColor: follow ? Colors.white : navy,
        tooltip: 'Ikuti ${focus.name}',
        onPressed: () {
          setState(() => follow = true);
          map.move(cur.value, zoom);
        },
        child: Icon(follow ? Icons.my_location : Icons.location_searching),
      ),
      body: Stack(children: [
        FlutterMap(
          mapController: map,
          options: MapOptions(
            initialCenter: cur.value,
            initialZoom: zoom,
            onMapReady: () => ready = true,
            onPositionChanged: (camera, hasGesture) {
              zoom = camera.zoom;
              // digeser manual -> berhenti mengikuti
              if (hasGesture && follow) setState(() => follow = false);
            },
          ),
          children: [
            TileLayer(
              key: ValueKey(routeMode), // ganti mode -> muat ulang tile
              urlTemplate: routeMode ? _routeTiles : _satelliteTiles,
              userAgentPackageName: 'com.adyafriansyah.teamtvlamsel',
            ),
            StreamBuilder<DatabaseEvent>(
              stream: db.child('history/${focus.id}/$day').onValue,
              builder: (context, snap) {
                final points = <LatLng>[
                  for (final c in snap.data?.snapshot.children ?? const [])
                    LatLng((c.value as Map)['lat'] * 1.0,
                        (c.value as Map)['lng'] * 1.0)
                ];
                return ValueListenableBuilder<LatLng>(
                  valueListenable: cur,
                  builder: (_, p, __) => PolylineLayer(polylines: [
                    // garis disambung sampai posisi marker saat ini
                    Polyline(
                        points: [...points, p],
                        color: routeMode ? const Color(0xFF25D366) : amber,
                        strokeWidth: routeMode ? 6 : 5,
                        borderColor: routeMode ? Colors.black54 : Colors.transparent,
                        borderStrokeWidth: routeMode ? 2 : 0),
                  ]),
                );
              },
            ),
            // anggota lain (tidak ikut bergerak mulus)
            MarkerLayer(markers: [
              for (final m in team)
                if (m.id != focus.id)
                  routeMode
                      ? Marker(
                          point: LatLng(m.lat, m.lng),
                          width: 40,
                          height: 40,
                          child: avatar(m.name, Colors.cyan))
                      : Marker(
                          point: LatLng(m.lat, m.lng),
                          width: 90,
                          height: 56,
                          child: Column(children: [
                            label(m.name, Colors.black87),
                            const Icon(Icons.location_on,
                                color: Colors.cyan, size: 32),
                          ]),
                        ),
            ]),
            // orang yang dipantau: marker bergerak mulus + kecepatan
            ValueListenableBuilder<LatLng>(
              valueListenable: cur,
              builder: (_, p, __) => ValueListenableBuilder<double>(
                valueListenable: kmh,
                builder: (_, k, __) => MarkerLayer(markers: [
                  routeMode
                      ? Marker(
                          point: p,
                          width: 40,
                          height: 40,
                          child: avatar(focus.name, const Color(0xFF25D366),
                              sub: '${k.round()} km/j'))
                      : Marker(
                          point: p,
                          width: 130,
                          height: 56,
                          child: Column(children: [
                            label('${focus.name} · ${k.round()} km/j',
                                Colors.black87),
                            const Icon(Icons.location_on,
                                color: amber, size: 32),
                          ]),
                        ),
                ]),
              ),
            ),
            const RichAttributionWidget(
              attributions: [
                TextSourceAttribution('© MapTiler'),
                TextSourceAttribution('© OpenStreetMap contributors'),
              ],
            ),
          ],
        ),
        // pilih mode peta: satelit atau peta jalan (rute saja)
        Positioned(
          top: 10,
          left: 0,
          right: 0,
          child: Center(
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: navy,
                  selectedBackgroundColor: navy,
                  selectedForegroundColor: Colors.white),
              segments: const [
                ButtonSegment(
                    value: false,
                    icon: Icon(Icons.satellite_alt),
                    label: Text('Satelit')),
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.alt_route),
                    label: Text('Rute')),
              ],
              selected: {routeMode},
              onSelectionChanged: (s) => setState(() => routeMode = s.first),
            ),
          ),
        ),
      ]),
    );
  }
}
