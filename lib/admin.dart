import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'live.dart';
import 'main.dart';

/// Status admin disimpan di database (admins/<uid>). Password dicek oleh
/// aturan database (database.rules.json), BUKAN di dalam aplikasi, jadi tidak
/// bisa dibongkar dari APK. Huruf besar/kecil tidak berpengaruh.
class AdminAuth {
  static Future<bool> isAdmin() async {
    try {
      final s = await db
          .child('admins/$uid')
          .get()
          .timeout(const Duration(seconds: 8));
      return s.exists;
    } catch (_) {
      return false;
    }
  }

  /// Mengembalikan null jika berhasil, atau pesan error.
  static Future<String?> login(String pw) async {
    try {
      await db
          .child('admins/$uid')
          .set(pw.trim())
          .timeout(const Duration(seconds: 8));
      return null;
    } on FirebaseException catch (e) {
      return e.code == 'permission-denied'
          ? 'Password salah'
          : 'Gagal: ${e.message}';
    } catch (_) {
      return 'Tidak ada koneksi, coba lagi';
    }
  }

  static Future<void> logout() async {
    try {
      await db.child('admins/$uid').remove();
    } catch (_) {}
  }
}

class AdminLoginDialog extends StatefulWidget {
  const AdminLoginDialog({super.key});
  @override
  State<AdminLoginDialog> createState() => _AdminLoginDialogState();
}

class _AdminLoginDialogState extends State<AdminLoginDialog> {
  final pw = TextEditingController();
  String? error;
  bool busy = false;

  Future<void> submit() async {
    if (pw.text.trim().isEmpty || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final err = await AdminAuth.login(pw.text);
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        busy = false;
        error = err;
      });
    }
  }

  @override
  void dispose() {
    pw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Login admin'),
        content: TextField(
          controller: pw,
          obscureText: true,
          autofocus: true,
          onSubmitted: (_) => submit(),
          decoration:
              InputDecoration(hintText: 'Password admin', errorText: error),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: busy ? null : submit,
              child: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Masuk')),
        ],
      );
}

class _Entry {
  final String id, name, place;
  final bool online, sos;
  final int? at;
  _Entry(this.id, Map v, int nowMs)
      : name = '${v['name'] ?? '(tanpa nama)'}',
        place = '${v['place'] ?? '-'}',
        sos = v['sos'] == true,
        at = (v['at'] as num?)?.toInt(),
        online = v['active'] == true &&
            v['at'] is num &&
            nowMs - (v['at'] as num).toInt() < 10 * 60 * 1000;
}

String _ago(int? at) {
  if (at == null) return 'belum pernah update';
  final d = DateTime.now()
      .difference(DateTime.fromMillisecondsSinceEpoch(at));
  if (d.inMinutes < 1) return 'baru saja';
  if (d.inMinutes < 60) return '${d.inMinutes} menit lalu';
  if (d.inHours < 24) return '${d.inHours} jam lalu';
  return '${d.inDays} hari lalu';
}

class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  void say(BuildContext c, String t) =>
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));

  Future<bool> ask(BuildContext c, String title, String body) async =>
      await showDialog<bool>(
        context: c,
        builder: (_) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Batal')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: red),
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Hapus')),
          ],
        ),
      ) ??
      false;

  Future<void> run(BuildContext c, Future<void> Function() job, String ok) async {
    try {
      await job();
      if (c.mounted) say(c, ok);
    } catch (e) {
      if (c.mounted) say(c, 'Gagal: $e');
    }
  }

  Future<void> deleteMember(BuildContext c, _Entry e) async {
    if (!await ask(c, 'Hapus ${e.name}?',
        'Lokasi dan semua riwayat rute ${e.name} akan dihapus permanen.')) {
      return;
    }
    if (!c.mounted) return;
    await run(c, () => db.update({'team/${e.id}': null, 'history/${e.id}': null}),
        '${e.name} dihapus');
  }

  Future<void> deleteIdle(BuildContext c, List<_Entry> idle) async {
    if (idle.isEmpty) return;
    if (!await ask(c, 'Hapus ${idle.length} anggota tidak aktif?',
        'Lokasi dan riwayat rute mereka akan dihapus permanen. Anggota yang sedang aktif tidak ikut terhapus.')) {
      return;
    }
    if (!c.mounted) return;
    await run(c, () {
      final u = <String, Object?>{};
      for (final e in idle) {
        u['team/${e.id}'] = null;
        u['history/${e.id}'] = null;
      }
      return db.update(u);
    }, '${idle.length} anggota dihapus');
  }

  Future<void> cleanOldRoutes(BuildContext c) async {
    if (!await ask(c, 'Bersihkan riwayat rute lama?',
        'Riwayat rute semua anggota sebelum hari ini akan dihapus permanen.')) {
      return;
    }
    if (!c.mounted) return;
    await run(c, () async {
      final today = DateTime.now().toString().substring(0, 10);
      final snap = await db.child('history').get();
      final u = <String, Object?>{};
      for (final m in snap.children) {
        for (final day in m.children) {
          if (day.key != today) u['history/${m.key}/${day.key}'] = null;
        }
      }
      if (u.isNotEmpty) await db.update(u);
    }, 'Riwayat rute lama dibersihkan');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Panel admin'),
          actions: [
            IconButton(
              tooltip: 'Keluar dari admin',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await AdminAuth.logout();
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ],
        ),
        body: StreamBuilder<DatabaseEvent>(
          stream: db.child('team').onValue,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text('Database: ${snap.error}'));
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            final list = <_Entry>[
              for (final c in snap.data!.snapshot.children)
                if (c.value is Map) _Entry(c.key!, c.value as Map, nowMs)
            ]..sort((a, b) {
                if (a.online != b.online) return a.online ? 1 : -1;
                return (a.at ?? 0).compareTo(b.at ?? 0); // paling lama di atas
              });
            final idle = list.where((e) => !e.online).toList();
            return ListView(padding: const EdgeInsets.all(16), children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: red, padding: const EdgeInsets.all(14)),
                onPressed: idle.isEmpty ? null : () => deleteIdle(context, idle),
                icon: const Icon(Icons.delete_sweep),
                label: Text('Hapus semua tidak aktif (${idle.length})'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(14)),
                onPressed: () => cleanOldRoutes(context),
                icon: const Icon(Icons.timeline),
                label: const Text('Bersihkan riwayat rute hari-hari lalu'),
              ),
              const SizedBox(height: 16),
              Text('Semua lokasi tersimpan (${list.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (list.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('Belum ada data lokasi.')),
              for (final e in list)
                Card(
                  color: Colors.white,
                  child: ListTile(
                    leading: Icon(e.sos ? Icons.sos : Icons.circle,
                        color: e.sos ? red : (e.online ? green : Colors.grey)),
                    title: Text(e.name,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        '${e.online ? 'Aktif' : 'Tidak aktif'} · ${_ago(e.at)}\n${e.place}'),
                    isThreeLine: true,
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'del') {
                          deleteMember(context, e);
                        } else if (v == 'hist') {
                          if (await ask(context, 'Hapus riwayat rute?',
                                  'Semua riwayat rute ${e.name} akan dihapus.') &&
                              context.mounted) {
                            run(context,
                                () => db.child('history/${e.id}').remove(),
                                'Riwayat ${e.name} dihapus');
                          }
                        } else if (v == 'sos') {
                          run(context,
                              () => db.child('team/${e.id}').update({'sos': false}),
                              'SOS ${e.name} dimatikan');
                        }
                      },
                      itemBuilder: (_) => [
                        if (e.sos)
                          const PopupMenuItem(
                              value: 'sos', child: Text('Matikan SOS')),
                        const PopupMenuItem(
                            value: 'hist', child: Text('Hapus riwayat rute')),
                        const PopupMenuItem(
                            value: 'del',
                            child: Text('Hapus anggota & semua datanya')),
                      ],
                    ),
                  ),
                ),
            ]);
          },
        ),
      );
}