# GyroGolf: the phone is the console, the TV is the monitor

## Decision (Nov 2026)

The **host phone runs the whole game and renders it**; the TV app only decodes and shows the picture.
A Pixel 9 Pro (Tensor G4) has many times the GPU and RAM of the Hisense TV (1.8 GB, Mali), so the
graphics budget is no longer set by the TV.

```
 other phones (controllers) ──ws://phone:8765/ws──┐
                                                  ▼
 HOST PHONE: controller UI on its own screen + game server + physics/rules + 3D render
      │ private off-screen display (TV resolution) ─▶ hardware H.264 encoder (zero-copy)
      └──────────── TCP :8766, 20 Mbps, 1080p60 ───────────▶ TV app: hardware decoder ─▶ screen
```

- The existing on-TV game stays in the TV app as the **fallback** until the new path reaches parity.
- A Windows PC host stays an optional **Ultra** target later (same game, same protocol, picture by HDMI or streaming).

## Answers to the design questions

**1. Picture path phone → TV: own stream (option b).**
- **(a) Cast second screen: not possible.**
  - The Cast Remote Display API (`CastRemoteDisplayClient` / `CastRemoteDisplayLocalService`) is deprecated, is a no-op on Android 12 and later, and its support check always returns false.
  - Pixel "Cast screen" is system mirroring and offers apps no Presentation display.
  - A custom Cast receiver would be a web page running on the TV, which means TV rendering again (and it needs a paid Cast developer registration).
- **(b) Own stream: chosen and built in Phase 1.**
  - The phone creates a *private virtual display* whose surface is the input surface of the MediaCodec H.264 encoder. The game draws into it as an Android `Presentation`.
  - Frames go GPU → encoder with no copies.
  - Over TCP (`TCP_NODELAY`, low-latency Wi-Fi lock), the TV app feeds Android's hardware decoder in `KEY_LOW_LATENCY` mode and renders straight to a `SurfaceView`.
  - If the network falls behind, the TV skips to the next key frame instead of lagging, and the phone drops frames and asks the encoder for a key frame.
  - The TV app advertises itself as `_gyroscreen._tcp`, so the phone lists it automatically; typing its IP also works.
- **(c) Plain screen mirroring** still works as a last resort: the existing TV app plus phone mirroring. It is not needed.
- **Latency:**
  - The TV logs *capture → decoded* latency every 2 s, from a phone↔TV clock sync.
  - **Latency test** (lobby, host only) shows the same millisecond clock on the phone and on the TV picture. A photo of both gives glass-to-glass.
  - Target: under 100 ms. The shot plays after the swing, so this is fine for golf.

**2. The phone is also the club.**
- The gyroscope runs on its own thread at `THREAD_PRIORITY_URGENT_DISPLAY`, at 200 Hz, with hardware timestamps.
- The detector (`shared/swing.js`) is unchanged and replay-tested against the 6 real recordings, so frame-rate hiccups can't change a swing's result: every sample carries its own time.
- Phase 1 caveat: the controller page and the game page share Android's single WebView renderer process. A heavy moment in the game (course load) can delay UI updates, though not the gyro timing. If testing shows any effect, the game moves to a separate `:host` process; Godot (Phase 2) removes the shared renderer anyway.

**3. Thermals and battery over an 18-hole round (1–2 h).**
- The Android thermal API drives the game:
  - status *moderate*: 30 fps;
  - *severe* or worse: 30 fps at 75% resolution;
  - back to 60 fps when it cools.
- Thermal headroom, battery % and charging state are in the host bar on the phone and in the `GyroGolfPerf` logs every 2 s.
- The phone shows "plug the phone in" below 25% when not charging. Recommend playing on the charger.

**4. Multiplayer.**
- The host phone runs the WebSocket server (port 8765) and advertises `_gyrogolf._tcp`, exactly like the TV did.
- The room code and QR code are drawn on the TV picture, so other phones join the host phone with the unchanged protocol.
- The host's own controller joins over the loopback.

**5. Engine.**
- **Phase 1** (this build) streams the *current* game, rendered on the phone at a new **Ultra** tier: native 1080p, antialiasing, real-time 4K shadow maps, finest terrain everywhere, 20k trees, sharper ground texture.
  - This proves the pipeline, latency and thermals with real rounds instead of a greybox.
  - The jump in visual quality comes in Phases 2–3.
- **Phase 2: Godot 4 on the phone** (Vulkan Mobile renderer), embedded through Godot's Android library in the same `Presentation`/virtual display, so the stream, server, discovery and thermal code are reused unchanged.
  - The swing detector stays in the controller.
  - Physics, rules, difficulty and the importer are ported to GDScript and must pass the same JSON test vectors as the JS.
- **Phase 3 art:**
  - CC0 PBR textures (Poly Haven, ambientCG);
  - real 3D trees with impostors;
  - GPU grass;
  - bunkers and water;
  - physical sky;
  - broadcast cameras.
  - Quality tiers are driven by the phone's capability and its thermal headroom. Licences go in `LICENSES/ASSETS.md`.

## Phases

1. **Pipeline (built, builds 8–9):**
   - Phone hosts and renders (current game, Ultra tier) and streams H.264 to the TV app.
   - Discovery, the latency test, thermal and battery handling, perf telemetry.
   - The TV app is a monitor plus the fallback game.
2. **Godot renderer on the phone (started, build 10):**
   - Done: `godot/` project (Godot 4.5.1, Mobile/Vulkan). It renders the course from
     `scripts/export-godot.mjs`, which uses the same terrain, surfaces and tree list as the physics.
     It has CC0 photo-scanned turf, sand and soil, real 3D trees in two LODs, ponds, a scattering sky
     with clouds, ACES tone mapping, 4-split shadows and broadcast cameras. It ships as the
     standalone `gyrogolf-preview.apk` so it can be judged on the phone.
   - `docs/renders/` holds each build's old-versus-new screenshots (same hole, same camera), rendered
     in CI-like conditions with `godot --path godot -- --shot=<dir>`.
   - Next:
     - run the course export on the phone, so imported courses like Augusta appear;
     - host the Godot view in the phone-host `Presentation`, so it streams to the TV;
     - port ball flight, HUD, mini-map and meter (checked against the JS test vectors);
     - grass tufts, mowing detail, bunker lips, tree variety, water reflections.
3. **Art** (above).
4. **Polish:** tracer, audio (streamed with the video), shot history, settings, optional Windows Ultra host.

## Measurements wanted from each test build

Capture→decode latency (p50/p95), glass-to-glass (latency-test photo), TV decoded fps and drops, phone
encoder fps, Wi-Fi kbps, thermal status and headroom over 20 minutes, battery % per hour, swing feel
unchanged.
