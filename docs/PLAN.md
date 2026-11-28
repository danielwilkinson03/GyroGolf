# GyroGolf: a phone-only game, cast to the TV

**Decision (Nov 2026):** the phone does everything: it senses the swing, runs the game and renders
it with Godot. A **Cast to TV** button mirrors the phone's screen to the TV with standard Google Cast
screen mirroring.

The Android TV app, the TV-rendered three.js display and the custom phone→TV H.264 stream are
retired. They keep shipping only until the phone game reaches parity.

```
phone (app.gyrogolf)
 ├─ Godot 4.5 (Mobile/Vulkan)    course, ball flight, cameras, HUD + controls (landscape, full screen)
 ├─ native plugin (Kotlin)       200 Hz gyro thread · Cast button + cast detection · thermals · battery
 └─ game core (JS, headless)     SwingDetector + calibration + difficulty + physics + rules (shared/*)
        └── screen mirroring (Google Cast) ──▶ TV with Chromecast / Google TV built in
```

## Design constraints, answered

1. **Cast is mirroring, so the game is landscape and full screen.**
   - The HUD is drawn for both screens: hole card, wind, mini-map, aim, club, shape/height/spin,
     Practice and READY.
   - Controls hide during address and the swing, and the power meter takes over.
   - **Cast to TV** opens the system cast picker (`android.settings.CAST_SETTINGS`). If that's
     missing, use Quick Settings → Screen cast.
   - Cast detection is logged as `GyroGolfCore cast state` and switches on a slightly larger *TV
     layout*. It uses:
     - Android 15+'s screen-recording callback (`DETECT_SCREEN_RECORDING`);
     - the live-video media route;
     - presentation displays.
   - The menu also has a manual *TV layout* toggle in case a phone doesn't report casting.
   - A custom Cast Web Receiver (game on the TV, controls on the phone) is an option only if
     mirroring proves inadequate.
2. **Latency.**
   - Mirroring adds about 150–300 ms. The swing result is shown on the phone at once (haptic,
     power meter, readout), and no input waits for the TV picture.
   - Glass-to-glass: photograph the phone and TV together during a ball flight; the HUD has a
     frame counter in the FPS line.
3. **Swinging while rendering.**
   - The gyroscope runs on its own `THREAD_PRIORITY_URGENT_DISPLAY` thread at 200 Hz with hardware
     timestamps. Samples go straight to the core, never through Godot's frame loop.
   - The detector, calibration and difficulty are the unchanged JavaScript. `npm test` runs the 6
     real recordings, plus a test that feeds a recorded drive through the core's gyro path.
4. **Orientation.**
   - The UI is locked to landscape, but you still hold the phone like a club. The detector works in
     the sensor's own frame (top of the phone toward the ball, screen facing the target), so screen
     orientation doesn't change it.
   - A new app means a fresh calibration, so it asks you to calibrate once.
5. **Thermals and battery.**
   - 60 fps, or 30 when the thermal status is at least light or Battery Saver is on.
   - Dynamic 3D resolution between 0.6 and 1.0.
   - The thermal-headroom API is used; a warning appears at thermal status 2 or above, plus a
     "plug in for long rounds" hint when the battery is below 20%.
   - Every 5 s a `GyroGolfPerf` line logs fps, p50/p95, CPU and GPU ms, triangles, draw calls,
     scale, thermal status, headroom, battery, cast state and gyro Hz.
6. **Multiplayer:** Phase B. The host phone runs the same WebSocket protocol (`shared/rooms.js` over
   the existing Kotlin `GameServer`). Other phones join as controllers through QR or NSD.
7. **No cast needed:** the game is fully playable on the phone alone.
8. **Courses.**
   - The demo course and Augusta National (imported in CI from OpenStreetMap) are bundled.
   - Import on the phone, with Overpass mirror fallback, comes in Phase B; the core already has the
     importer.
   - Weather, physics, scoring, OB/drops, mini-map, power meter, shaping, practice swings and
     difficulty are in Phase A. Resume comes in Phase B.
9. **TVs without Cast built in** need a Chromecast or a Google TV Streamer, or another Google TV
   device.

## Phases

- **A (build 11):**
  - single-player round on the phone;
  - gyro plus the unchanged detector, calibration and difficulty;
  - demo course and Augusta;
  - ball flight, broadcast chase camera, tracer, aim line, mini-map, practice ghost putts, scorecard;
  - Cast button and TV layout;
  - fps, thermal and battery caps;
  - visual pass 1 (crisp edges, horizon, foliage).
- **B:** OSM import on the phone, multiplayer join, resume, settings parity. Then remove the TV app
  and the stream code from the release.
- **C:** visual pass towards PGA 2K quality, audio and more camera work.
