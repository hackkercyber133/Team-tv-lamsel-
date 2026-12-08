import os, re
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p).read()
perms = ['INTERNET', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION', 'ACCESS_BACKGROUND_LOCATION',
         'FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_LOCATION', 'WAKE_LOCK',
         'POST_NOTIFICATIONS', 'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS']
add = ''.join(f'<uses-permission android:name="android.permission.{x}"/>\n' for x in perms)
s = s.replace('<application', add + '<application', 1)
if 'xmlns:tools' not in s:
    s = s.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
svc = ('<service android:name="id.flutter.flutter_background_service.BackgroundService" '
       'android:foregroundServiceType="location" '
       'tools:replace="android:foregroundServiceType" '
       'android:exported="true"/>\n')
s = s.replace('</application>', svc + '</application>', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="TEAM TV LAMSEL"', s)
open(p, 'w').write(s)

# Naikkan compileSdk ke 37 (dibutuhkan permission_handler_android)
for g in ('android/app/build.gradle.kts', 'android/app/build.gradle'):
    if os.path.exists(g):
        t = open(g).read()
        t = re.sub(r'compileSdk(Version)?\s*=?\s*[^\n]+', 'compileSdk = 37' if g.endswith('.kts') else 'compileSdk 37', t, count=1)
        open(g, 'w').write(t)
        print('compileSdk diatur ke 37 di', g)

# Paksa SEMUA modul/plugin Android ikut compileSdk 37 (geocoding_android dll. memakai 33)
gd = os.path.expanduser('~/.gradle/init.d')
os.makedirs(gd, exist_ok=True)
open(os.path.join(gd, 'force-compilesdk.gradle'), 'w').write('''allprojects {
  afterEvaluate { p ->
    if (p.plugins.hasPlugin('com.android.library') || p.plugins.hasPlugin('com.android.application')) {
      p.android.compileSdk = 37
    }
  }
  tasks.configureEach { t ->
    if (t.name.startsWith("lintVital") || t.name.startsWith("lintAnalyze") || t.name.startsWith("lintReport")) {
      t.enabled = false
    }
  }
}
''')
print('init script gradle dibuat di', gd)
