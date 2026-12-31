# Real swing recordings

Raw gyroscope data from real phones, replayed through `SwingDetector` by `game/tests/test_swing_recordings.gd`.

**File name:** `<kind>-<count>-<device>[-anything].json`

- `kind`: `full` | `half` | `chip` | `putt` | `waggle`
- `count`: how many swings the recording contains, so how many must register (`0` for `waggle`)
- `device`: e.g. `pixel9pro`

Example: `full-3-pixel9pro.json` = three full swings recorded on a Pixel 9 Pro.

**Contents:** a JSON array of rows `[t_ms, rx, ry, rz]`. Rates are rad/s in the phone's frame
(x = right edge, y = top edge, z = out of the screen) and t is in milliseconds. This is the same
data the app passes to `window.__ggNative.onGyro`. Stand still for about a second before each swing.

Recordings made by the rebuilt app have three more numbers per row: `ax, ay, az`, acceleration in
m/s² including gravity.

**Recording one:** in the app, record swings, stop, and share the file from the share sheet. Then
rename it to match the pattern above.
