# GyroGolf
Golf game where an Android phone is the club, the console and the renderer: it reads the real swing from the gyroscope, plays real courses in live weather, and can be cast to a TV. The game is `gyrogolf.apk` (package `app.gyrogolf`), Android 8+, tested on a Pixel 9 Pro.

The older TV app, phone controller app and browser version still ship until the phone game matches them (`docs/PLAN.md`). New features go in the phone game only.

## Commands
- Install: `npm ci` (Node 20+; CI uses 22)
- Test: `npm test` (run before every commit; takes seconds)
- Bundle the game core for the phone game: `node scripts/build-web.mjs core`
- Build the old apps: `cd android && ./gradlew assembleRelease :phone:testReleaseUnitTest` (JDK 17 + Android SDK)
- Build `gyrogolf.apk`: needs Godot 4.5.1 and the Android SDK. The exact steps are in `.github/workflows/android.yml`.
- Install to a phone: see `INSTALL.md`
- Add a course: `npm run import-course -- --near <lat>,<lon> --name "<name>" --id <id>`

## See it working
- Old TV/controller screens, no device needed: `npm run build:web && node scripts/e2e-android-web.cjs <shots-dir>`. Phone-host mode: `node scripts/e2e-phone-host.cjs <shots-dir>`. Both need Playwright.
- Phone game on a desktop: run `node scripts/core-server.mjs`, then `godot --path godot -- --auto --shots=<absolute-dir>` (Godot 4.5.1 and a display). <!-- verify: the Godot half has not been run in a cloud session -->
- Phone game on Android: `scripts/smoke-android.sh <apk> <out-dir> [serial]`. CI runs it on an emulator before publishing.
- Open the smoke pictures before relying on them. In build 14, Android's "Viewing full screen" pop-up covered the game in both, though the test passed. Delete this line once that is fixed.

## Layout
- `shared/`: swing detection, physics, clubs, rules, difficulty, course model and importer. Used by every version.
- `public/core/`: the phone game's logic, with no drawing. Messages are documented in `docs/CORE_PROTOCOL.md`.
- `godot/`: what the phone game draws (scripts, shaders, textures). `godot/core/` and `godot/addons/gyrogolf/bin/` are generated; don't edit them.
- `android/godotcore/`: native plugin for the phone game (gyroscope, cast, heat, battery)
- `android/common/`: Kotlin shared by the plugin and the old apps
- `android/tv/`, `android/phone/`, `public/display/`, `public/controller/`, `server/`: the old TV, controller and browser versions
- `courses/`: course files. `scripts/`: bundling, importing and test drivers.
- `test/`: automated tests. `test/fixtures/swings/` holds real swing recordings.
- `docs/PLAN.md`: design decisions and phases. Read before starting a feature.
- `docs/PRODUCT.md`: what this is for and how to settle a product question. Read before adding or changing a feature.
- `docs/SECURITY.md`: what must stay safe. Read before touching saved data, permissions, sign-in, network code or build automation.

## Rules
- Every recording in `test/fixtures/swings/` must pass in `npm test`. Never edit or delete a recording, or change its expected count, to make a test pass.
- Gyroscope samples go from the native sensor thread straight to the core. Never route them through Godot's frame loop.
- Keep swing, physics and rules code in `shared/`. Godot only draws what the core sends.
- When a core message changes, update `docs/CORE_PROTOCOL.md` in the same commit.
- Changes to the swing measurement that make old calibrations wrong must bump `CAL_VERSION` in `public/core/core.js`, so players are asked to recalibrate.
- Keep the publish job in `.github/workflows/android.yml` dependent on the smoke test. Build 11 shipped unplayable without it.
- Never change the package name `app.gyrogolf` or the signing key: updates would stop installing over the top.
- Keep the Godot version the same in `.github/workflows/android.yml` and `android/godotcore/build.gradle.kts`.
- Add each new third-party asset and its licence to `LICENSES/ASSETS.md`.
- Never commit secrets, API keys or passwords. Use environment variables. The one exception is the signing key in `android/keystore/`, explained in `docs/SECURITY.md`.

## Keeping this file current
- When a change alters commands, layout or rules, update this file in the same commit/PR.
- Delete lines that reference files or commands that no longer exist.

## Owner
- Owner (Daniel) is not a developer. After any build or test, summarize in plain English: what ran, whether it passed, and anything he must check himself on the real phone (swing feel, casting, heat).
