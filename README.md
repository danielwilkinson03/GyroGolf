# ⛳ GyroGolf

Wii-Sports-style golf where **your phone is the club** and **your TV shows the course**:
real courses from around the world, played in the course's real, live weather.

> **New (build 11):** GyroGolf is becoming a **phone-only** game: `gyrogolf.apk` (package
> `app.gyrogolf`). The phone senses the swing, runs the game and renders it with Godot, and a
> **Cast to TV** button mirrors it to a Chromecast / Google TV. See [docs/PLAN.md](docs/PLAN.md),
> [docs/CORE_PROTOCOL.md](docs/CORE_PROTOCOL.md) and [INSTALL.md](INSTALL.md). The TV app and
> browser versions below stay until the phone game reaches parity.

- **Phone = club.** Hold your phone like a golf grip and swing. The gyroscope measures how fast
  you swing, whether the face is open or closed at impact, your swing path and your tempo.
- **TV = course.** Open the display page on anything connected to the TV: cast a browser tab,
  use a smart-TV browser, or plug in a laptop. It shows a 3D view of the hole, follows the ball in flight,
  and keeps the HUD readable from the sofa.
- **Real courses.** Course layouts are imported from OpenStreetMap: every mapped tee, fairway, green,
  bunker, water hazard, tree and out-of-bounds line. Elevation comes from open terrain data.
  Search for a course on your phone and it's imported in a minute or two.
- **Real conditions.** Live wind (with gusts), temperature, humidity, pressure and the last 3 days of
  rain at the course, from [Open-Meteo](https://open-meteo.com). Rain softens greens and fairways.
  Air density changes carry (altitude matters). Green speed is set by Stimpmeter reading.
- **Up to 4 players**, each on their own phone. Stroke play with honours, farthest-from-the-hole
  order, penalties (water: drop + 1, out of bounds: stroke and distance) and a scorecard.

## Android apps (no computer needed)

The main way to play: a **TV app** for Google TV / Android TV and a **phone app** for the club,
built for free by GitHub Actions on every push. See **[INSTALL.md](INSTALL.md)** for downloads and
`adb` commands.

- **TV (`app.gyrogolf.tv`):** a small Kotlin shell that runs the same three.js display and `shared/`
  game code in a WebView, which is the most reliable 3D path on Google TV (Chrome's WebView has
  WebGL2 and updates through the Play Store). Natively it adds a LAN WebSocket server for up to 4
  phones, network discovery (`_gyrogolf._tcp`), on-device course storage and an allow-listed fetch
  proxy for OpenStreetMap, terrain tiles and Open-Meteo. Remote: D-pad to move, OK to select,
  Back to pause or exit. "Play with remote" lets one person play without a phone.
  Also: a Wii-style power meter fed live by the phone with the caddie's target marked (shot power,
  or putting pace for the actual green), a mini-map of each hole, graphics presets
  (Auto/Low/Medium/High) with adaptive resolution, and generated course detail where open data is
  too coarse: sunken bunkers with lips, raised greens with gentle contours, raised tee boxes, first
  cut of rough, painted tree shadows, billboard trees and a cloudy sky.
- **Phone (`app.gyrogolf.phone`):** a Kotlin shell around the controller UI. It reads the gyroscope
  natively at about 200 Hz into the same `SwingDetector`, and handles the socket to the TV,
  vibration, keep-awake, portrait lock, QR scanning (ZXing) and discovery.
- **Build:** `npm run build:web` bundles the JS with esbuild into `build/web/{tv,phone}`. Gradle runs
  it automatically, so you can just run `cd android && ./gradlew assembleRelease`.
  `node scripts/e2e-android-web.cjs` drives both bundles end to end in headless Chromium with
  stand-ins for the native bridges.

The Node server below is still there for development and browser play.

## Quick start (browser + Node server)

```bash
npm install
```

```bash
npm start
```

Then:

1. **TV:** open `http://<your-computer>:8080/display/` and cast or mirror it to the TV.
2. **Phones:** scan the QR code on the TV (or open the URL and enter the 4-letter room code).
3. The first phone to join is the **host**. It picks the course, holes, tees, conditions, skill level,
   green speed and units, then taps **Start round**.

No phone handy? `http://localhost:8080/display/?local` plays on the computer alone:
<kbd>←</kbd>/<kbd>→</kbd> aim (<kbd>Shift</kbd> for fine), <kbd>↑</kbd>/<kbd>↓</kbd> club,
hold <kbd>Space</kbd> for power (about 1 s = full swing), <kbd>Enter</kbd> to start or continue.

### HTTPS: phones need it for motion sensors

iOS and Android only expose the gyroscope to pages served over **HTTPS**. Pick one:

- **Tunnel (easiest):** run `cloudflared tunnel --url http://localhost:8080` (or ngrok), then start
  the server with `PUBLIC_URL=https://<your-tunnel-host> npm start` so the QR code points at the tunnel.
- **Local certificate:** `npm run cert` creates a self-signed cert in `certs/`, and the server switches
  to HTTPS automatically. Phones will show a warning that you have to accept once. For a warning-free
  setup, use [mkcert](https://github.com/FiloSottile/mkcert) and set `TLS_KEY` / `TLS_CERT`.

If sensors aren't available, the controller falls back to a **touch swing**: swipe down, then flick up.

### Casting to the TV

The display is an ordinary web page, so anything that can show a browser tab on the TV works:

- **Chromecast / Google TV:** in Chrome, ⋮ → *Cast…* → *Cast tab*.
- **AirPlay:** open the display page in Safari on a Mac, then use Screen Mirroring to an Apple TV or AirPlay TV.
- **Smart-TV browser / Fire TV Silk:** open the display URL directly.
- **HDMI:** a laptop plugged into the TV, with the page full-screen.

A dedicated Google Cast receiver app (so the phone can cast with no computer involved) is on the roadmap.

## How to swing

Hold the phone in portrait with both hands, like a club grip:

- the **top of the phone points down at the ball** (it's the shaft), and
- the **screen faces the target** (it's the club face).

Tap **Ready to swing** and hold still. When the phone buzzes you're at address. Swing.

| What the phone measures | How it's used |
|---|---|
| Peak angular speed on the downswing | Club-head speed, relative to your calibrated full swing |
| Rotation about the shaft, address → impact | Face angle: open = starts right and slices, closed = hooks (right-handed) |
| Tilt of the swing plane at impact | Swing path: in-to-out or out-to-in, which adds curve |
| Backswing ÷ downswing time | Tempo: around 3:1 gives a centred strike, rushing costs smash factor |

Use **Calibrate swing** in the lobby (3 comfortable full swings) so 100% matches *your* swing.
**Controller settings** has left-handed mode and invert toggles for face and path, in case a phone
model reports an axis the other way round. Putting uses a separate, more sensitive pendulum mode.

## Importing real courses

From the phone (host): **Lobby → Add a real course**, search (e.g. "Pebble Beach", "St Andrews Old
Course"), then tap a result.

From the command line:

```bash
npm run import-course -- --near 56.3433,-2.8030 --name "Old Course" --id st-andrews-old
```

```bash
npm run import-course -- --osm way/123456789 --id my-club --stimp 11
```

Courses are saved to `courses/<id>.json` and appear in the course list.

**What's imported:** the course boundary (leaving it is OB), `golf=hole` lines with par, stroke index
and number, every tee box (back tee = championship), fairways, greens (with a generated fringe
collar), bunkers, water and lateral hazards, rough, cart paths, woods, scrub and heath (as deep rough),
individual mapped trees with their heights, and pin positions where they are mapped. Elevation is sampled
on a 3 m grid from the Terrarium terrain tiles.

**How faithful is it?** As faithful as the data. OpenStreetMap golf mapping is excellent for famous
courses and patchy for some local ones. A course needs at least `golf=hole` lines to be playable.
The global terrain data is about 10–30 m resolution in most places, so large landforms are real but
subtle green contours are smoothed out. Swapping in national 1 m LiDAR (USGS 3DEP, UK Environment
Agency, etc.) is the main roadmap item for "every detail intact".

## Architecture

```
phone (controller)  ──ws──▶  server (relay + APIs)  ◀──ws──  TV (display, authoritative game)
  gyroscope → SwingDetector       rooms, QR, course list,          Course model, physics,
  club / aim / swing messages     weather proxy, OSM import        Round rules, three.js scene
```

| Path | What |
|---|---|
| `shared/physics.js` | Ball flight: drag + Magnus lift (fitted to TrackMan tour data), spin decay, wind with height profile, air density from temp/pressure/humidity/altitude; bounce, spin-check, slope-following roll, Stimpmeter greens, cup capture, trees |
| `shared/swing.js` | Swing state machine (address → backswing → top → impact) from gyro samples |
| `shared/clubs.js` | 14 clubs + putter, D-plane launch model, lie effects (rough, bunker, …) |
| `shared/course.js` | Rasterised surfaces, bilinear terrain heights, normals, tree canopy lookup |
| `shared/round.js` | Turn order, penalties, scoring, caddie club suggestion (simulates every club in current conditions) |
| `server/` | Static files, WebSocket rooms, `/api/courses`, `/api/conditions`, `/api/search-courses`, `/api/import` |
| `scripts/import-course.js` | OpenStreetMap (Overpass) + terrain tiles → course JSON |
| `scripts/make-demo-course.js` | Generates the bundled fictional 9-hole demo course |
| `public/display/` | TV app (three.js) |
| `public/controller/` | Phone app |

```bash
npm test
```

The test suite covers the physics calibration (driver / 7-iron / PW carries within 6% of tour averages),
wind, altitude, Stimpmeter roll and putts dropping; swing detection (power, face, path, putting, waggles);
round rules and penalties; room relay; and an end-to-end course import against a mocked Overpass and tile server.

## Roadmap

- 1 m LiDAR elevation where available, for real green contours
- Google Cast receiver app + native phone app (higher gyro sample rates, no HTTPS setup)
- Golfer avatar and swing animation; ball-tracer camera angles
- Shot shaping helpers, practice range, match play / skins, online play between houses
- Course data editor for filling in missing OSM details (pin sheets, tee names)

## Data & credits

- Course layouts © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, ODbL 1.0.
- Elevation: Terrarium terrain tiles (Mapzen / Tilezen, hosted on AWS Open Data).
- Weather: [Open-Meteo](https://open-meteo.com) (CC BY 4.0).
- "GyroGolf Links" is a procedurally generated demo course and not a real place.
