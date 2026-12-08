# KKN Optics – mobile app

```
Phone (Flutter APK) ──VPN──► server.py (FastAPI) ──HTTPS──► LibreNMS ──SNMP──► Juniper
```

The LibreNMS token stays on the server. Each tech logs in with their own username.

## 1. API server (on a box reachable over the VPN)

```bash
pip install -r requirements.txt
```

Add to `.env`:

```
LIBRENMS_URL=https://librenms.kkn.com.pk/api/v0
LIBRENMS_TOKEN=<new token>
APP_SECRET=<long random string>     # python3 -c "import secrets;print(secrets.token_hex(32))"
APP_TOKEN_HOURS=12
SNMP_COMMUNITY=<read-only SNMP community of the switches>   # needed for LIVE
```

Create logins:

```bash
python3 adduser.py add ali "Ali Raza"
python3 adduser.py list
python3 adduser.py delete ali
```

Run it:

```bash
uvicorn server:app --host 0.0.0.0 --port 8000
```

Test it: open `http://<server-ip>:8000/docs` in a browser.

Edit `pop_names.json` to change POP display names.
Keep `users.json` and `.env` out of git (add both to `.gitignore`).

## 2. Build the APK (on your PC)

You need the Flutter SDK (https://docs.flutter.dev/get-started/install/windows) and Android Studio (for the Android SDK).
Check your setup with `flutter doctor`.

```powershell
cd C:\DEV\nms
flutter create --org pk.com.kkn --project-name kkn_optics --platforms android app
```

Then copy in the provided `app/pubspec.yaml` and `app/lib/*.dart`, overwriting the generated ones.
Delete `app/test/widget_test.dart`.

Edit `app/android/app/src/main/AndroidManifest.xml`:

1. Above `<application`, add:
   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   ```
2. Inside the `<application ...>` tag, add these attributes:
   ```xml
   android:label="KKN Optics"
   android:usesCleartextTraffic="true"
   ```
   The cleartext setting is needed because the server is plain HTTP inside the VPN.

Build:

```powershell
cd app
flutter pub get
flutter run                  # test on a phone connected by USB
flutter build apk --release
```

The APK is written to `app\build\app\outputs\flutter-apk\app-release.apk`.
Share it with the team. On Android, they allow "Install unknown apps" for that one install.

## Using the app

1. Connect the VPN.
2. Enter the server address (e.g. `http://10.x.x.x:8000`), then username and password.
3. Pick a POP, then a switch, to see every optic port. Problems are listed first.
4. You can filter by ALARM/WARN/OK, search by port or description, or tap a port to see its thresholds and lanes.
5. The port screen auto-refreshes every 60 s; pull down to refresh by hand.

LibreNMS updates its readings every 5 minutes.

## LIVE mode (new)

LibreNMS only polls every 5 minutes, so the app reads the optics **straight from the switch** (SNMP GET) when live:

- **Port screen**: LIVE is on by default. Refreshes every 2 s, shows Rx/Tx, link state, a trend ("rising +3.2 dB in 10 s") and a rolling graph with the low-warn / low-alarm lines. Pauses when the app goes to the background.
- **Switch screen**: tap the bolt icon to refresh every port every 5 s.
- **CLI**: `python optics.py lhe-1505gm-m1 --watch xe-0/0/4`

Requirements: set `SNMP_COMMUNITY` in `.env`, and the API server must be able to reach the switches on UDP 161
(the same path LibreNMS uses; allow the new server's IP in the switches' SNMP client list). It only sends read-only GETs.
New files: `snmp.py` (no packages needed). Endpoint: `GET /api/devices/{id}/live?port=xe-0/0/4`.
