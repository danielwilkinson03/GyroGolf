# GyroGolf
Golf game that runs entirely in one Android app: the phone is the club, runs the game and draws it, and casts to any TV that supports casting. It plays imported real courses in live weather, with multiplayer. Tested on a Pixel 9 Pro.

**Status: being rebuilt from the ground up (decided 28 Dec 2026).** Everything here from build 14 or earlier is the old game. Use it only as context: read it for ideas and known bugs, don't extend it. It may be changed or deleted.

## Commands
The rebuild replaces this section and Layout in the same commit that adds its first code.
- Install: `npm ci` (old game; Node 20+)
- Test: `npm test` (old game; run before every commit until the new game has its own tests)
- Build: the old apps are no longer built. The rebuild adds its own workflow.
- Install to the phone: the owner downloads the APK straight to the phone. Never require a computer or `adb` to install, play or send logs.
- See it working: the new game has no way yet. Its first build must include a way for Claude to open the app and take pictures of it without the owner's phone.

## Layout
Old game, context only:
- `shared/`, `public/`, `server/`, `scripts/`: JavaScript swing detection, physics, rules, importer, and the browser and TV screens
- `godot/`, `android/`: the Godot phone game, its native plugin, and the retired TV and controller apps
- `README.md`, `INSTALL.md`, `docs/PLAN.md`, `docs/CORE_PROTOCOL.md`: describe the old game

Kept for the rebuild:
- `test/fixtures/swings/`: real gyroscope recordings from a Pixel 9 Pro. The README there explains the format.
- `docs/PRODUCT.md`: what this is for and how to settle a product question. Read before adding or changing a feature.
- `docs/SECURITY.md`: what must stay safe. Read before touching saved data, permissions, sign-in, network code or build automation.

## Rules
- The finished game is one phone app. Never add a TV app, a server or a computer that players need.
- The new swing detection must pass every recording in `test/fixtures/swings/` in automated tests. Never edit or delete a recording, or change its expected count, to make a test pass.
- Drawing the game must never delay or drop gyroscope samples.
- Never publish a build unless an automated run opened the app and reached a playable hole. Old build 11 shipped stuck on its loading screen.
- That run must save pictures, and you must look at them. In old build 14 the check passed while an Android pop-up covered the game in both pictures.
- The app must let the player save and share its logs from the phone.
- Once the new app has been installed, never change its package name or signing key, so updates install over the top. It installs beside the old game, not over it.
- The signing key exists only in the GitHub Actions secrets `GYROGOLF_KEYSTORE_BASE64` and `GYROGOLF_KEYSTORE_PASSWORD`. Never print it, commit it or put it in a build artifact. Never reuse the old key from the repo's history.
- This repo is written to be public. Never put names, email addresses, home network details, exact locations or private links in files.
- Add each third-party asset and its licence to `LICENSES/ASSETS.md`.
- Never commit secrets, API keys or passwords. Use GitHub Actions secrets or environment variables.

## Keeping this file current
- When a change alters commands, layout or rules, update this file in the same commit/PR.
- Delete lines that reference files or commands that no longer exist, and the Status section once the old game is gone.

## Owner
- The owner is not a developer. After any build or test, summarize in plain English: what ran, whether it passed, and anything the owner must check on the real phone (swing feel, casting, heat).
