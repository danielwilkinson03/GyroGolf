# Game core protocol (phone-only app)

The game core (`public/core/core.js`) holds all the game logic and draws nothing. The Godot app sends
it commands and renders the events it sends back. Every message is one JSON object with a type field
`t`.

- **On the phone:** the core runs in a hidden WebView owned by the native plugin
  (`android/godotcore`).
  - Godot calls `GyroGolf.cmd(json)`.
  - Events arrive as the `core_event(json)` signal.
  - Gyroscope samples go from the plugin's 200 Hz sensor thread straight into the core; they never
    pass through Godot.
- **On a desktop:** `node scripts/core-server.mjs` runs the same core and serves it over
  `ws://127.0.0.1:8790`. The Godot project connects to it automatically when the plugin isn't present.
- **Tests:** `test/core.test.js` drives the core directly, including a real recorded swing fed
  through the gyro path.

## Commands (Godot → core)

| `t` | fields | |
|---|---|---|
| `init` | | → `courses` |
| `start` | `courseId, holes, tee, conditions, level, difficulty, units, name?` | → `loading`, `course`, `loaded`, `hole` |
| `introDone` | | flyover finished → `turn` |
| `aim` / `aimSet` / `aimReset` | `delta` / `deg` | → `turn` |
| `club` / `clubSet` | `dir` / `id` | → `turn` |
| `shape` | `key` (`curve` \| `height` \| `spin`), `v` (−1, 0 or 1) | → `turn` |
| `ready` / `practice` | | arms the swing detector → `swingState`, `meter`… |
| `cancel` | | leave the swing or calibration |
| `simSwing` | `power, face?, path?` | a swing without sensors (tests, desktop) |
| `shotShown` | | renderer finished the flight → next `turn` or `scorecard` |
| `next` | | after the scorecard → `hole` or `menu` |
| `calibrate` | | → `cal` events |
| `settings` | any of `holes, tee, conditions, level, difficulty, units, lefty, name` | → `prefs` |
| `quit` | | → `menu` |

## Events (core → Godot)

- **`courses`** `{list, prefs}`
- **`course`**: the course as the physics sees it.
  - `{id, name, terrain{cols, rows, cellSize, minX, minY}, surface{cols, rows, res, minX, minY}, holes}`
  - Plus three base64 fields:
    - `heights`: Float32, terrain grid;
    - `surfaceCodes`: one byte per 1 m cell, codes as in `SURF` in `shared/course.js`;
    - `trees`: Float32 `x, y, h, w, kind`.
- **`hole`** `{number, par, lengthM, tee, pin, line, wind}`
- **`turn`**: everything for the current shot.
  - Position: `{ball, pin, dist, elev, lie, stroke}`.
  - Aim and club: `aim` (degrees, 0 = north), `club, clubId, suggested, putting, powerHint, target, shape`.
  - Conditions and prediction: `wind{speed, rel}`, and `preview`, the predicted flight `[[x, y, z], …]`.
  - Also `balls, needsCal`.
- **`swingState`** `{state: arming|address|backswing|whiff|cancelled, text}`
- **`meter`** `{phase, value, target}`
- **`shot`**: one stroke.
  - Flight: `path [[x, y, z, t], …]`, `landingT`, `result`, `rest`.
  - Outcome: `holed, penalty, message, lie, strokes`.
  - `stats`: `clubSpeed, ballSpeed, launchDeg, spinRpm, carry, total`, face and path as played,
    `faceRead, pathRead, tempo`.
  - `swing`: the readout.
- **`practice`** `{text, ghost: path | null, swing}`: a ghost ball on the first practice stroke of
  each putt.
- **`scorecard`** `{last, totals, scores, holes}`
- **`cal`** `{state: swing|done|cancelled, text, speeds, prefs?}`
- **`menu`**, **`prefs`**, **`error`**

Coordinates: course metres, x = east, y = north, z = up. Godot uses (x, z, −y).
