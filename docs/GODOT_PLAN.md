# GyroGolf on Godot: render somewhere else, show it on the TV

## Goal

Near-photoreal graphics that don't depend on the TV's own hardware. A console works the same way:
the PS5 renders and the TV only shows the picture.

```
 phone (controller app, unchanged)  ──ws://host:8765/ws──▶  GAME HOST (Godot)  ──picture──▶  TV
   gyro → SwingDetector                same protocol           renders + simulates           HDMI, or a
   QR / discovery / manual IP           as today                                             streaming app
```

## Game hosts (one Godot project, three exports)

| Host | Renders | Picture reaches the TV via | Tier |
|---|---|---|---|
| **Windows PC** (first target) | Forward+ renderer, full PBR, SDFGI/SSAO, volumetric fog, dense grass, real 3D trees | **HDMI** cable, or **streaming**: Sunshine on the PC + Moonlight on the TV (both free, Moonlight has an Android TV app), or Steam Link | High / Ultra |
| Console-class box later (Nvidia Shield, Google TV Streamer, mini PC) | Mobile or Forward+ renderer | HDMI | Medium / High |
| **On the TV itself** (Android TV export, `app.gyrogolf.tv2`) | Mobile/Compatibility renderer | it *is* the TV | Low (fallback) |

The current WebView TV app (`app.gyrogolf.tv`) keeps working, unchanged, until the Godot version
reaches parity.

## What stays the same

- **Phone app and protocol:** `hello / join / joined / lobby / phase / turn / shot / swing /
  swing-progress / aim / club / shape / practice / settings / start / next / restart-round /
  quit-round / remove-disconnected / clear-players / kicked / search / import / …`. The phone
  connects to whichever host is running.
- **Room codes, QR join (`gyrogolf://join?h=&p=&r=`), resume, lobby behaviour.**
- **Game logic.** The swing detection stays on the phone. The ball physics, rules, difficulty,
  importer and conditions (`shared/*.js`) are ported to GDScript one-to-one and checked against the
  same test vectors. The replay fixtures and physics expectations become shared JSON test data, so
  JS and GDScript must agree.

## Host responsibilities

- **WebSocket server:** Godot 4 `TCPServer` plus `WebSocketPeer.accept_stream()` on port 8765, path
  `/ws`, running the room logic from `shared/rooms.js`.
- **Discovery:**
  - Android TV: a small Kotlin Godot plugin registering `_gyrogolf._tcp` (same as today).
  - Windows: mDNS responder for the same service name, plus a UDP broadcast fallback the phone app
    will also listen for.
  - QR and manual IP work everywhere.
- **Streaming notes:**
  - Sunshine/Moonlight forward the PC's picture and sound, while the phone talks straight to the PC
    over Wi-Fi. Their input paths are not used.
  - The lobby shows the PC's IP and QR code, so joining is the same as today.
  - Latency target: under 50 ms glass-to-glass on a wired PC and 5 GHz Wi-Fi TV, which is fine for
    golf because the shot plays after the swing.
- **Perf telemetry:** a `GyroGolfPerf` JSON line every 5 s (logcat on Android, stdout plus a log
  file on Windows), plus a `{t:"perf"}` WebSocket message to the host phone for a dev overlay.

## Phases (revised for render-elsewhere)

1. **Skeleton:**
   - A Godot 4 project with Windows and Android TV exports.
   - The WebSocket server speaking today's protocol; discovery; QR and room code; the lobby.
   - A greybox hole. The unchanged phone app joins and swings.
   - CI builds the Windows `.zip` and the `app.gyrogolf.tv2` APK onto the same `latest` release.
2. **Port the game:** course import (OSM → terrain/surfaces), physics, rules and drops, difficulty,
   mini-map, HUD, power meter, resume, perf stats.
3. **Art, tiered:**
   - Every tier: CC0 PBR materials (Poly Haven, ambientCG), HDRI skies, tree models with impostors,
     GPU grass, bunkers, water, cascaded shadows.
   - Ultra/High on PC; Low on the Android TV export.
   - Asset licences listed in `LICENSES/ASSETS.md`.
4. **Polish:** broadcast cameras, tracer, audio, shot history, settings.

## Setup on your Windows PC (Phase 1 will pin exact versions after CI proves them)

- Godot 4.x (the exact version will be pinned) plus its export templates.
- Sunshine on the PC and Moonlight on the TV, only if you stream rather than use HDMI.
- No Android SDK or JDK needed locally: CI builds the Android exports.
