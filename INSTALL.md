# Installing GyroGolf on Google TV and Android phones

Two sideloaded apps. During play there is no computer or server involved: the TV runs the
whole game and the phones connect to it directly over your home Wi-Fi.

| App | File | Package | Launch activity |
|---|---|---|---|
| TV (Google TV / Android TV) | `gyrogolf-tv.apk` | `app.gyrogolf.tv` | `app.gyrogolf.tv/.MainActivity` |
| Phone controller (Android 8+) | `gyrogolf-phone.apk` | `app.gyrogolf.phone` | `app.gyrogolf.phone/.MainActivity` |

## Download

Every push to `claude/youthful-allen-nxqidz` builds both apps and replaces the files on the
rolling **`latest`** release, so these URLs never change:

- https://github.com/danielwilkinson03/GyroGolf/releases/download/latest/gyrogolf-tv.apk
- https://github.com/danielwilkinson03/GyroGolf/releases/download/latest/gyrogolf-phone.apk
- https://github.com/danielwilkinson03/GyroGolf/releases/download/latest/SHA256SUMS.txt

The repo is private, so those links only work in a browser where you are signed in to GitHub.
From a terminal, use the GitHub CLI (`gh auth login` once):

```bash
gh release download latest --repo danielwilkinson03/GyroGolf --pattern 'gyrogolf-*.apk' --pattern SHA256SUMS.txt --clobber
```

```bash
sha256sum -c SHA256SUMS.txt
```

## One-time device setup

**Google TV**
1. *Settings → System → About →* select *Android TV OS build* 7 times to unlock Developer options.
2. *Settings → System → Developer options →* turn on **USB debugging**. On newer Google TV
   devices, also turn on **Wireless debugging**.
3. Find the TV's IP address: *Settings → Network & Internet →* your network.

**Phone**
1. *Settings → About phone →* tap *Build number* 7 times.
2. *Settings → System → Developer options →* turn on **USB debugging** (plug in via USB) or
   **Wireless debugging** (to pair over Wi-Fi).

## Connect adb

TV, on devices that use the classic network adb on port 5555 (e.g. Chromecast with Google TV):

```bash
adb connect <TV_IP>:5555
```

Accept the "Allow USB debugging?" prompt on the TV (tick *Always allow*).

TV or phone with **Wireless debugging** (Android 11+): open *Wireless debugging → Pair device
with pairing code*, then run these with the IP, ports and code it shows:

```bash
adb pair <IP>:<PAIRING_PORT> <PAIRING_CODE>
```

```bash
adb connect <IP>:<CONNECT_PORT>
```

Phone over USB needs no connect step. Check what's attached (the first column is the serial used with `-s`):

```bash
adb devices -l
```

## Install

```bash
adb -s <TV_SERIAL> install -r gyrogolf-tv.apk
```

```bash
adb -s <PHONE_SERIAL> install -r gyrogolf-phone.apk
```

If Play Protect warns about an unknown app, choose *Install anyway*.

## Update

Download the new APKs (see above) and run the same commands. `-r` replaces the app in place and
keeps its data, including imported courses on the TV and calibration on the phone:

```bash
adb -s <TV_SERIAL> install -r gyrogolf-tv.apk
```

```bash
adb -s <PHONE_SERIAL> install -r gyrogolf-phone.apk
```

Each CI build has a higher version code, so updates always install over the top. Reinstalling an
older build needs `-r -d` (allow downgrade).

## Launch

```bash
adb -s <TV_SERIAL> shell am start -n app.gyrogolf.tv/.MainActivity
```

```bash
adb -s <PHONE_SERIAL> shell am start -n app.gyrogolf.phone/.MainActivity
```

GyroGolf also appears in the Google TV *Apps* row (with its banner) and in the phone's app
drawer. On the phone, tap **Scan the TV's QR code**, pick the TV from the discovered list, or type
the address shown on the TV (e.g. `192.168.1.20:8765`). Phone and TV must be on the same network.
Guest networks and "AP/client isolation" block devices from reaching each other.

### GyroGolf: the phone-only game (`gyrogolf.apk`, package `app.gyrogolf`)

This is the game from build 11 on. The phone senses the swing, runs the game and draws it.

```bash
adb -s <PHONE_SERIAL> install -r gyrogolf.apk
```

```bash
adb -s <PHONE_SERIAL> shell am start -n app.gyrogolf/com.godot.game.GodotApp
```

1. Open **GyroGolf** (landscape). The first time, tap **Calibrate swing** and take 3 full swings.
2. Pick the course, difficulty and weather, then **Start round**.
3. Aim with the « ‹ Aim › » buttons or by dragging across the course. Change club with ‹ › and the
   shot shape with the three buttons. Then tap **READY** and swing the phone like a club: top of the
   phone toward the ball, screen facing the target.
4. **To play on the TV:** tap **Cast to TV** (in the start menu or ☰) and pick your TV. This needs
   a TV with Chromecast / Google TV built in, or a Chromecast / Google TV Streamer plugged into it.
   Phone and TV must be on the same Wi-Fi. If the button doesn't open the cast picker, pull down
   Quick Settings → **Screen cast**.
5. Keep the phone plugged in for long rounds. ☰ → **Show FPS** shows fps, thermal state, battery and
   cast state.

Logs:

```bash
adb -s <PHONE_SERIAL> logcat -s GyroGolfCore GyroGolfPerf godot chromium
```

Smoke test, on a real phone too: `scripts/smoke-android.sh gyrogolf.apk out/ <PHONE_SERIAL>`. It
launches the app, checks that the start menu is fully on screen, taps **Start round**, and checks that
hole 1 is playable. CI runs the same test on an Android emulator before every release, and the
release has its screenshots attached: `smoke-menu.png` and `smoke-hole1.png`.

The old TV and controller apps below still ship until the phone game reaches parity.

### Play on TV with the phone rendering (best graphics)

1. Open GyroGolf on the TV. It waits for a phone (port **8766**) and shows its IP in the lobby hint.
2. On the host phone, under **📺 Play on TV — this phone renders**, tap the TV in the list (or type
   its IP), enter your name and tap **Start on this TV**.
3. The TV switches to the phone's picture. The phone keeps the controller UI and joins its own game.
   Other players join the host phone by scanning the QR code on the TV picture.
4. **Stop hosting** is in the phone lobby. Pressing Back twice on the TV returns it to its own lobby,
   and the phone keeps reconnecting.

Keep the phone on its charger for long rounds. Its thermal state, battery and stream stats show in
the bar at the top of its screen.

## Check versions, logs and debugging

```bash
adb -s <TV_SERIAL> shell dumpsys package app.gyrogolf.tv | grep versionName
```

```bash
adb -s <TV_SERIAL> logcat -s GyroGolfTv GyroGolfScreen GyroGolfPerf GyroGolfServer GyroGolfNsd chromium
```

```bash
adb -s <PHONE_SERIAL> logcat -s GyroGolfHost GyroGolfStream GyroGolfPerf GyroGolfPhone chromium
```

Both apps allow WebView debugging: with the device connected over adb, open `chrome://inspect`
in desktop Chrome to see the game's console, network requests and frame rate.

**Performance:** press Back during a round, then choose **Show FPS** for an on-screen readout
(fps, p50/p95 frame time, CPU ms per frame, quality preset, render scale). The same numbers are in
`window.__ggPerf` (read it from the `chrome://inspect` console). Graphics presets (Auto / Low /
Medium / High, plus Ultra when a phone hosts) are on the TV lobby's **Graphics** button and in the phone host's settings. Auto is
Low on TVs. Every preset lowers its render resolution when frames run slow and raises it again once
they're consistently fast.

## Uninstall

Uninstalling the TV app deletes imported courses.

```bash
adb -s <TV_SERIAL> uninstall app.gyrogolf.tv
```

```bash
adb -s <PHONE_SERIAL> uninstall app.gyrogolf.phone
```

## Signing

Both apps are signed with one RSA-3072 key in `android/keystore/gyrogolf.jks`, committed to this
private repo with its passwords in `android/keystore/keystore.properties`. Every CI build signs
the same way, so updates install over the top.

Certificate SHA-256: `20:FC:39:0A:91:9C:1A:5C:3F:2F:0B:E7:42:96:8B:3A:3C:0E:A0:EF:7B:F9:1C:04:33:61:53:9A:1C:8E:E6:ED`

Trade-off: anyone with read access to the repo can sign an APK that Android accepts as an update
to these apps. That only matters if they can also get it onto your devices, which still requires
adb access to them. If the repo ever becomes public or gains collaborators you don't fully trust,
move the keystore into GitHub Actions secrets and rotate it. Rotating means one uninstall and
reinstall, which loses the TV's imported courses. Keep a backup of the keystore: if it's lost,
the same applies.
