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

**Recording one:** on the phone, go to Lobby → Controller settings → Record swings → Start
recording, swing, Stop recording, pick the kind and count, then Save & share. Files are also saved
on the phone, where you can pull them with:

    adb pull /sdcard/Android/data/app.gyrogolf.phone/files/recordings/
