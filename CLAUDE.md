# GyroGolf
Golf game that runs entirely in one Android app: the phone is the club, runs the game and draws it, and casts to any TV that supports casting. It plays imported real courses in live weather, with multiplayer. Tested on a Pixel 9 Pro. The same game also builds as a web page for iPhones.

**Read `docs/ARCHITECTURE.md` before changing code.** It says which folder belongs to which piece and how the pieces talk. The old game is only in the git history (commit 9dd218f, `shared/` and `godot/`): look there for ideas and known bugs, don't copy its structure.

## Commands
Godot is downloaded on first use; nothing else to install.
- Test: `tools/test.sh`, or `tools/test.sh swing` for the test files whose name contains "swing". Run before every commit.
- See it working: `tools/screenshots.sh [out-dir]` opens the real app, plays a shot and saves pictures. Look at them.
- See round options in the real app: run the scene `res://tests/options_pictures.tscn -- <existing out-dir>`. It plays a sunset scramble with moved flags and takes a mulligan.
- See the cameras: `tools/shots.sh [out-dir] [flyover drive approach bunker putt]` saves pictures and a clip. Look at them after changing `stage/` or models.
- See the golfer: `tools/golfer_pictures.sh [out-dir] [clip]` saves pictures of the poses, every choice of hair and clothes, and the lighter models, or a film of every animation. Look at them after changing `art/golfer/`.
- See the course: `tools/render_views.sh out-dir [views] [weathers] [course file] [hole]` saves pictures from typical spots and prints the drawing cost. Look at them after changing `render/` or `assets/nature/`; the views and weathers are listed in `game/tests/render_views.gd`.
- See the practice ground (needs a screen, like any scene below): `res://tests/range_view.tscn -- <out-dir>`. Look at the pictures after changing `practice/practice_ground.gd` or `practice_scenery.gd`.
- Rebuild trees, grass, ground and skies: the scripts in `art/nature/`, with Python 3.13 and `pip install bpy numpy pillow scipy`. Run `fetch.py` first; each script's first lines say what it makes. Change the script, not the model files.
- See every screen and menu (add yours in `game/tests/gallery_<piece>.gd`): `tools/ui_pictures.sh [out-dir] [name]` saves each one at phone and TV sizes and reports anything cut off, overlapping or too small to tap.
- Try a real course import (needs internet): `"$GODOT" --headless --path game -s res://tests/import_tool.gd -- <out-dir> "course name"` after `source tools/env.sh`. It saves the course and a picture from above, and an automated golfer plays every hole. Look at the picture after changing `importer/`.
- Add a course that the map has only an outline of, or fix one it has wrong: `art/courses/trace.py` traces holes from public laser surveys and aerial photos (its first lines say how), then `game/tests/bake_course.gd` builds the course file. Check hole lengths against the printed scorecard and look at both pictures. Never invent a hole.
- Run any scene the same way: `xvfb-run -a "$GODOT" --path game res://path/to/scene.tscn` after `source tools/env.sh`.
- Build: `tools/build.sh arm64` makes `build/gyrogolf-arm64.apk` (the first run downloads about 2 GB).
- `.github/workflows/app.yml` tests, builds and plays a hole on an emulator, then publishes the download as release `pr-<number>` for a pull request or `latest` for the default branch. Its pictures are in the `emulator` artifact and on the release.
- The game offers players the newest `latest` release, but only in builds of the default branch. Keep the release title ending in `(build N)` and the file name `gyrogolf-latest.apk`, or installed games stop finding updates.
- Rebuild the golfer (Python 3.13): `pip install bpy==5.3.1 numpy scipy pillow`, then in `art/golfer/` run `python build.py`, `python motion.py` and `python animate.py`, once for the man and once with `GOLFER_BODY=b` set for the woman. About 3 minutes each. Change the scripts, not the models.
- iPhone web version: `tools/build-web.sh` makes `build/web/` (needs `pip install pillow`). `node tools/web/check.mjs <out-dir>` plays a hole in it as an iPhone would (needs Playwright), `node tools/web/check_iphone.mjs <out-dir>` does so in the iPhone simulator on a Mac, `node tools/web/test_motion.mjs` tests its motion timing. `.github/workflows/web.yml` runs all of them and publishes nothing. Its iPhone pictures are also in the job's log, as base64 lines that start with `PICTURE`.
- Native plugin alone, with its tests: `tools/build-plugin.sh` (`tools/build.sh` runs it too)
- Rebuild the sounds from their recordings: `pip install numpy scipy pyarrow requests && python3 game/audio/source/make_sounds.py`. Needs ffmpeg. Change the script, not the sound files. Use only CC0 recordings: the repo is public, so licences that ban sharing the files don't fit.
- Change what the caddie or commentator says: edit the lines in `game/audio/source/make_voices.py`, run it, then run it with `--check`, which listens to every recording and lists misheard ones. Its first lines say what to install. The music comes from `game/audio/source/make_music.py`.
- Install to the phone: the owner downloads the APK straight to the phone. Never require a computer or `adb` to install, play or send logs.

## Layout
- `game/`: the Godot project. One folder per piece, see `docs/ARCHITECTURE.md`.
- `android/`: the native plugin (sensors, casting, sharing). Only `game/platform/platform.gd` talks to it; `game/addons/gyrogolf/` puts it in the app
- `art/`: Blender scripts that make the models: `nature/` for the course, `golfer/` for the golfer, `items/` for clubs, ball and course items. `courses/` traces real courses from laser surveys and aerial photos
- `tools/`: scripts to test, picture and build
- `test/fixtures/swings/`: real gyroscope recordings from a Pixel 9 Pro. The README there explains the format.
- `docs/PRODUCT.md`: what this is for and how to settle a product question. Read before adding or changing a feature.
- `docs/SECURITY.md`: what must stay safe. Read before touching saved data, permissions, sign-in, network code or build automation.

## Rules
- Typed GDScript everywhere. Simple code, no unused options or abstractions. Comments say why, not what.
- Change only your piece's folder. Contract changes follow `docs/ARCHITECTURE.md`.
- Every piece has its own tests in `game/tests/test_<piece>.gd`.
- The finished game is one phone app, plus the same game as a web page for iPhones. The Android app comes first: the web version must never make it worse. Never add a TV app, a game server or a computer that players need.
- Putting the web version online for the first time needs the owner's OK.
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
- Delete lines that reference files or commands that no longer exist.

## Owner
- The owner is not a developer. After any build or test, summarize in plain English: what ran, whether it passed, and anything the owner must check on the real phone (swing feel, casting, heat).
