# How the game is put together

One Android app made with Godot 4.8 and typed GDScript, plus one small Kotlin plugin for the things only Android can do. All game code is in `game/` (`res://`). There is no server, no web view and no second app.

## The pieces
Each folder belongs to one piece of work. Change only your own folder; if you need something from another piece, use its public functions. Every piece starts as a working stub, so the whole game always runs.

| Folder | Public face | Does |
|---|---|---|
| `contracts/` | all the shared data types | Data only, and `BackgroundWork` for running slow work on a thread. Shared: see "Changing a contract" |
| `app/` | `App`, `Game`, `PerformanceGuard`, `Companion` | `App` wires everything together. `Game` runs a round and owns the truth. `PerformanceGuard` sets the picture quality and frame limit, and logs speed and heat |
| `platform/` + `/android/` | `Platform` (autoload), `Updater` | Motion sensors, vibration, casting, heat, logs, sharing, QR links, finding a newer version |
| `swing/` | `SwingDetector`, `Calibration` | Motion samples in, `SwingResult` out |
| `physics/` | `BallPhysics`, `Clubs`, `Caddie` | Swing to ball flight, bounce, roll; club advice and preview |
| `rules/` | `RoundRules` | Turn order, penalties, formats, scorecard |
| `course/` + `importer/` | `CourseLibrary`, `DemoCourse` | Saved courses; search and import of real ones |
| `weather/` | `WeatherService` | Live conditions and presets |
| `render/`, `assets/`, `/art/` | `CourseView` | Ground, grass, trees, water, sky, rain, and all models and materials, including the golfer |
| `stage/` | `ShotStage` | Cameras, balls, tracer, aim line, flyover, placing and animating the golfer |
| `ui/` | `GameUi` | Every menu, read-out and screen on the phone |
| `tv/` | `TvScreen`, `TvHud` | The widescreen picture for a TV, and the read-outs on it |
| `audio/` | `GameAudio` | Sound effects, the talking caddie, the commentator and the music |
| `net/` | `Session` | Several phones in one round |
| `practice/` | `Practice`, `PracticeBook`, `PracticePanel`, `PracticeScenery` | Driving range, putting green, contests, daily challenge: everything played with a `RoundConfig.mode` other than `round` |
| `coach/` | `SwingCoach`, `ClubDistances` | The player's own distances, advice, swing replay |
| `rivals/` | `Rivals`, `RivalGolfer`, `Tournament`, `Season`, `RealEvents` | Computer golfers, tournaments with a leaderboard and a cut, and a season on the real 2027 calendar |
| `records/` | `Records` | Rounds played, bests, handicap, achievements, backup |
| `tests/` | | One `test_<piece>.gd` or more per piece |

## The one idea: events and commands
`Game` is the only thing that changes a round. It takes **commands** and emits **events**. The screen, 3D stage and sound react to events and never call each other. On a guest phone in multiplayer the same events arrive over Wi-Fi, so every piece works there without knowing it.

Events and commands are a name and a Dictionary of plain values (no objects), so they can be sent to another phone. Contract types travel as `to_dict()`; read them with `TurnInfo.new().from_dict(data)`.

### Events
| Name | Data |
|---|---|
| `round` | id (stays the same when a round is resumed), restarts (id of the round this one starts again, or ""; the first of them after several restarts), course_id, course_name, config (RoundConfig), weather (WeatherState), players [PlayerInfo] |
| `hole` | hole (HoleData), index, count, weather (WeatherState: live weather is read again for each hole), fly_over. The stage flies over it unless fly_over is false, then says `flyover_finished` |
| `turn` | a TurnInfo. Sent twice after each change: at once, then again with `preview` filled in |
| `swing_state` | player_id, state: idle, arming, address, back, down, missed. text: a short tip after missed |
| `practice` | like `shot`, for a ghost ball; nothing is recorded |
| `shot` | player_id, club_id, aim_deg, swing (SwingResult), shot (ShotResult). The stage plays it, then says `shot_finished` |
| `outcome` | player_id, strokes, penalty, message, lie, pos, done; optional gimme, picked_up (done without holing out or a last try), and mulligan when the last shot was taken back; from practice and contests also mark_m (distance to the flag, or of the drive; -1 if it does not count), best_m and new_best (contests; everyone's tries so far are in the TurnInfo), side_m, tries and holed (practice ground). Shown 1.8 s |
| `scorecard`, `round_over` | see `RoundRules.scorecard()`; contest rows also have marks and best_m, and the card has tries |

`App` also sends these to this phone's `GameUi` and `GameAudio` only: `menu` (settings, courses, can_resume; `CourseView` gets it too, to send the crowd home), `loading` (text, fraction), `notice` (text), `courses`, `search_results`, `backup` (text, busy: for `BackupSheet`), `import_progress`, `import_done`, `calibration` (done, total, message, state while it runs: as in `swing_state`, finished), `lobby` (players, hosting, you: this phone's player id), `join_request` (code, in_round: ask the player before sending `join`), `hosted` (ok, error, code, link), `joined` (ok, error), `cast` (on), `cast_opened` (ok), `back` (Android's Back: go back one screen, ask before leaving a round, quit from the home screen), `update` (version: a newer one is ready, or "" for none), `coach` (the swing coach's report), `replay` (playing, interrupted: the live picture is back, last and best: which shots can be shown; while playing also angles, angle, slow, caption, rests_at), `video` (fraction, done, ok, error), `rivals` (the season or tournament changed: screens read it from `ui.rivals`), `round_dropped` (the saved round no longer counts and is gone), `leaderboard` (title, round, rounds, cut, rows [{position, name, to_par, thru, today, you}]), `device` (thermal, battery, charging, power_saver).

### Commands to `Game`
From the player whose turn it is: `aim` {delta or deg, floats}, `club` {id}, `shape` {key: curve/height/spin, value: -1.0..1.0}, `swing_state` {state, text}, `swing` {swing, practice}, `drop` (unplayable), `pick_up`. From whoever `TurnInfo.mulligan_for` names: `mulligan`.
From the host only: `intro_done`, `shot_shown`, `next`, `remove_player` {id}, `practice_spot` (plain values, listed at `PracticeRules.set_spot()`).

### Commands `GameUi` sends to `App`
`start_round` {config, players}, `resume_round`, `restart_round` (host only: same players and holes, as a new round; not in a tournament, where every score stands), `leave_round`, `arm` {practice, putting}, `disarm`, `calibrate`, `cancel_calibration`, `settings` (GameSettings fields), `cast`, `share_logs`, `backup` {to: share or file}, `restore` (refused during a round, lobby or course import), `start_recording`, `stop_recording` {label}, `search_courses` {text}, `import_course` (a search result), `cancel_import`, `remove_course` {id}, `host`, `scan_code`, `join` {code}, `leave_lobby`, `skip`, `replay` {shot: last or best, angle, slow, units}, `stop_replay`, `save_video` {as `replay`}, `cancel_video`, `share_video`, `coach` {player}, `get_update`. Anything else goes on to `Game`.

## Pieces beside the round
`SwingCoach`, `Records`, `Rivals`, `PracticeBook` and `Updater` are `Companion`s. App makes one of each, passes them every event the screen gets, and tells them who plays on this phone (`local_ids`). They ask for things with `command` and speak to this phone's screen and sound with `told`. A round never waits for them. Their own screens live in their own folder and find them on `ui` (`ui.records`).

- **Other things than a round** (`RoundConfig.mode`) run in the same `Game`. `Practice.rules_for` gives rules that extend `RoundRules` and override what differs; `saves()` false keeps them away from the saved round, `flies_over()` false skips the flyover. The driving range and greens are one built course, `PracticeGround`, with a hole for every target. Contests also work with other phones, which see the tries, the leader and the result; the practice ground and the daily challenge are for one phone.
- **The daily challenge** has no server: `DailyChallenge` works out the hole, the weather and (with `FlagPicker`) the flag from the date alone. Changing how it picks, or changing a built-in course, changes the challenge for that version of the game, so friends need the same version.
- **Computer golfers** are players with `PlayerInfo.rival` set. `Rivals` sends their swings to `Game.command` with their id. Nobody else can play for them, and players from other phones never have it set. `RivalGolfer.LEVELS` is how well each level swings, `TO_PAR` the scores they are tuned for.
- **Tournaments and the season** are played as ordinary rounds with `RoundConfig.event` set, by one player on this phone. Only that player's shots are played. The rest of the field gets hole scores from `FieldScores`, drawn from `CourseScores`: a tour pro's measured average on every hole of the season's courses. Measure again with `tests/rival_scores.gd` after a change to physics, the caddie, `LEVELS` or one of those courses. Everything is in the saved piece `season`. Guests on other phones see none of it.
- **Mulligans**: `RoundRules` keeps how things stood before the last shot and goes back to it. Allowed until the next player starts a swing, and after the hole's last shot from the scorecard.
- **Team formats** (scramble, best ball): `RoundRules.teams` says who plays with whom, from `RoundConfig.teams`. A scorecard row is then a team, with each player's own card in `members`. In a scramble every team mate's entry in `balls` moves to the best ball once all have played.
- **Chosen weather and light**: `WeatherService.for_round` puts the sun where it is at that time of day, today, at the course.
- **The flag** may stand somewhere else than on the course's own spot. Use the hole from the `hole` event or `RoundRules.hole()`, never `course.hole(n).pin`.
- **Clubs**: `Clubs.ORDER` is every club there is; `Clubs.bag(player)` is what this player carries, at most 14 with the putter. `Clubs.family(id)` says how a club looks, swings and sounds.
- **Saved files**: `Store.save_piece("name", {…})` for anything the player would miss. Backups are described below.
- **Rounds kept** (`records/`): `RoundRecorder` follows the events of this phone's owner, on a guest's phone too, and `RoundRecord` is the finished round. Practice and contests are not rounds. Team rounds and rounds with mulligans are kept, but left out of bests and the handicap. A round with `RoundConfig.counts` off, or that the player switched off from the pause menu, is not kept at all; the pause menu's choice is for that phone only.
- **Backups**: a new piece's file must be added to `Backup.OTHERS`, and its loader must cope with odd values, because a backup can come from anyone. After a restore App loads its whole scene again, so read saved files when starting.
- **Pictures of screens**: add `tests/gallery_<piece>.gd` with a static `scenes(gallery)`, and the tests and `tools/ui_pictures.sh` find it.

## World
- Metres, in Godot space: +x east, +y up, **-z north**. Headings are compass degrees; use `Heading`.
- Ground positions in `Vector2` are (x, z).
- `CourseData` is the single source for heights and surfaces. Physics and drawing must both read it. If the look needs different ground, change the course data, not the picture.
- A real course file can have woods in the surface grid without an outline. A club with several courses saves one file per course. Screens must show `CourseData.attribution`: the map and tree licences require it.
- Swing signs: face + is open, path + is in-to-out, already mirrored for left-handers.

## Main decisions
- **Two ways to play: on the phone, or on a TV with the phone as the remote** (`GameSettings.play_on_tv`). Casting is Android's own: the app opens the system picker, and it needs no TV app or fees. Android then offers most TVs as a second screen, and the game draws its own widescreen picture there (`TvPicture.kt`). The phone shows only what aiming and swinging need. The TV lags slightly, so timing cues (vibration, and the detector's own clock) stay on the phone. Sound follows Android's casting.
- **How the picture gets to the TV:** `App` moves the course and everything on it into `TvScreen.screen`, so it is drawn once, not twice. `tv_pack.gdshader` packs the finished picture to a third of its size, it is read back without waiting, and the plugin draws it on the TV's screen. Moving waits while a course is being built, and ends a replay. The log's "[tv] N pictures a second" says how well it goes.
- **A TV that can only copy the phone** gets the upright phone picture, as does a screen recording. The log's "[cast] screens" line says "own picture" for a TV that can do better.
- **The phone stays upright, always.** Nothing turns, in either way of playing. Every phone screen is laid out for an upright phone (`GameUi.CANVAS`), and with `GameUi.remote` on it leaves out what the TV shows. `TvHud` reads the same events as `GameUi`, so a new read-out for the course needs a place in both. `StageCamera` fits planned views to either shape.
- **The swing is measured on the phone that swings.** Motion samples carry the sensor's own time stamps, are collected on their own thread, and are handed over in batches. A slow frame delays a sample but never changes or drops it. `MotionQueue.kt` is that hand-over.
- **Multiplayer is several phones on one Wi-Fi or hotspot, or passing one phone around.** The host's phone runs `Game` and is the one that casts. Up to 4 players.
- **Results are repeatable.** The same swing, course, weather and seed give the same shot.
- **Never freeze.** Work over about 5 ms goes to `WorkerThreadPool`. Target: 60 frames a second, 30 when hot.
- **Outside services** (HTTPS only): `nominatim.openstreetmap.org` for course search, `overpass.private.coffee` (first, it welcomes apps) or `overpass-api.de` for course maps, `s3.amazonaws.com/elevation-tiles-prod` for heights, `dataforgood-fb-data.s3.amazonaws.com` for tree heights, `api.opengolfapi.org` for the scorecards of imported courses, `api.open-meteo.com` for weather, `api.github.com` to see if a newer version of the game is out. Google Play services supplies the QR scanner and may send Google its own usage statistics.

## The golfer model
`stage/` plays these and never poses bones. Origin: the ground under the ball, target along -Z, right-handed (the golfer stands on the -X side; `stage/` mirrors left-handers).
- `assets/golfer/golfer.glb` (a man) and `golfer_b.glb` (a woman) have the same parts and clips: `idle`, `celebrate`, `react_bad`, and `address_` and `swing_` for each of `driver`, `iron`, `chip`, `putt`.
- Every swing clip: 0.0 s address, 1.0 top, 1.25 impact, 2.2 finish, held to 3.0.
- `Golfer.create(body)` makes one. `dress(player, place)` shows the player's own design (`PlayerInfo.look`), or one of 8 ready-made looks by place in the round if they have none. `wear(look, shirt)` is a ready-made look for scenery. The choices are the tables at the top of `golfer.gd`; an unknown name from a newer app shows the first one.
- Looks and bags travel in `round`, so every phone and the TV dress each golfer the same.
- Three detail levels swap by distance from the camera (`Golfer.DETAIL_ENDS`). Everything is at most 35,000 triangles up close.
- Bone `club`: origin at the butt of the grip, +Y down the shaft, face toward -Z at address. Club models in `assets/items/club_*.glb` use the same origin and axes.

## Replays and videos
- **Every phone replays from the `shot` events it already gets** (`ShotReplay`), so nothing is sent for it. The shots of a hole are kept until the next hole. `ShotValue` picks the best one by strokes gained.
- **Drawing follows the shot's own clock.** `ShotShow` and `StageGolfer.pose` show any moment on request, so live play, slow motion and videos can't disagree. `ReplayDirector.Plan.clock` says which moment each screen frame shows.
- **The live game goes first**: any event but aiming ends a replay or a video.
- **Videos** are filmed frame by frame in a viewport of their own, not recorded from the screen, so menus never show and a slow phone still makes a smooth film. `VideoWriter.kt` encodes them with the phone's own encoder and `Gallery.kt` adds them to Movies/GyroGolf, which needs no permission. The sound comes from the rules in `GameAudio`, mixed by `ReplaySound`. The map credit is in the picture, because a shared video leaves the app.

## The swing coach
- `SwingCoach` stays on this phone. It pairs a swing the detector just measured with the `shot` event that follows, so practice swings, test swings and other phones' shots never count.
- Distances are what each swing would give on a calm day from a level fairway, worked out again with `BallPhysics`, so wind and lies don't blur the averages.
- Advice needs 8 swings and a fault that most of them share. Limits are at the top of `swing_advice.gd`.
- The replay's club follows the measurement; the hands and body come from the golfer's swing clip at the moment its club has turned as far. The path is approximate and the screen says so. The golfer is the player's own, saved with their swings.
- The caddie takes `PlayerInfo.club_power` into account once there are 5 full swings. It travels with the player, so it also works on a guest's turn. It decides which clubs reach; the strength asked for on a part swing is always the measured one that gets there. 100% stays the player's own full swing.
- Setting up the swing again starts distances and advice afresh, because it changes what counts as 100% and as straight.
- Saved as the piece `swings`: 20 swings a club, plus the last movement and the best of each kind, for at most 12 people told apart by name. Damaged parts are left out when it opens.

## Voices and music
- Every line is a recording in the app (`audio/voice/`), so nothing is synthesised on the phone and it works offline. `source/make_voices.py` holds the words and makes the recordings and `voice_lines.gd`.
- `Booth` is the one microphone: the caddie and the commentator queue there, so they can't overlap. It starts nothing new once a player gets ready to swing, is silent from the address on, and doesn't reuse a recording within 4 holes. Facts, such as distances, are exempt.
- `CaddieVoice` speaks before a shot and `Commentary` after it. Both only read events. The caddie tells no more than the screen: on pro difficulty nothing about wind or slope.
- With several phones, only the host's phone, the one on the TV, has commentary and music, and each phone's caddie talks to its own player.

## Several phones in one round
The guide to the messages is at the top of `game/net/session.gd`. What the other pieces need to know:
- **The code** is the second half of the host's Wi-Fi address, the port and a secret, so guests find the host without searching the network. The QR link also carries full addresses. Only private addresses are ever contacted.
- **A phone gets no events until its course is loaded** (`Session.course_ready`). Then the host sends `round`, `hole`, `turn` and the newest event, and live events follow. Late, returning and slow phones all take this path, so a guest can get `turn` while its flyover is still playing, or a `shot` straight after it.
- **Dropping out**: a place is kept for 3 minutes in a round and 20 seconds in the lobby, then `player_left` fires. The round waits meanwhile, unless the host removes the player.
- **Same phone, same player id**, from a secret key saved on that phone. That is how someone gets their ball back, and why a saved round can be hosted again.
- **Nothing from another phone is trusted.** `NetGuard` checks every command, event, player and course. A new `Game` event must be listed in `NetGuard.EVENTS`, and a new player command in `NetGuard.command`, or other phones ignore it. A test fails if an event is missing.
- **Playing between homes** would need a relay on the internet to replace `NetLink.connect_to` and the code; the messages and everything else stay the same.

## Changing a contract
Adding a field with a default to a type in `contracts/`, or a new event, is fine in any PR: also add it to the tables here. Never rename, remove or change the meaning of an existing one, and don't change another piece's function signatures, without agreeing it with the rebuild foundation thread first.

## Graphics: target and limits
The look to aim for is a realistic, professionally made golf game such as PGA TOUR 2K. Godot stays, with its Mobile renderer on Vulkan: it draws physically based materials, shadows and custom shaders on the phone, and everything can be built and checked in the cloud without paid licences or a computer. The realism has to come from the models, materials, lighting and density, which is where the old game fell short. A phone cannot run console effects at full quality, so prefer baked detail over real-time effects.

- **Assets** are modelled in Blender by scripts in `art/` (Python, `pip install bpy`), so they can be rebuilt and changed. They go into `game/assets/` as `.glb` in metres, +y up, facing -z, with the origin on the ground. Materials: albedo, normal, and one packed occlusion/roughness/metallic map.
- **Textures** are at most 2048 pixels for ground and 1024 for the rest, with mipmaps, compressed for the phone on import (VRAM compressed, ASTC).
- **Detail levels**: every repeated model has at least three, plus a far one (impostor or simple mesh). Trees, grass and rocks are drawn with `MultiMesh` or in chunks, never one node each.
- **Budget** on a Pixel 9 Pro at 60 frames a second, a starting point to correct with measurements from the phone: 800,000 triangles in view, 300 draw calls, 400 MB of textures, one shadow-casting sun, 3D drawn at 70 to 100% of screen size.
- **App size**: under 300 MB in all, and no single file in the repo over 50 MB.
- **What you see is what you hit**: tree height and crown radius, bunker shape and green shape come from `CourseData`. Scale models to fit it.
- **How the course is drawn**: `GroundData` turns a `CourseData` into pictures on worker threads: heights, distance to the edge of every surface, mowing direction, tree shade. They are global shader parameters (`course_*` in `project.godot`, shared code in `render/shaders/course.gdshaderinc`), so ground, grass and trees always agree. Nothing is rebuilt while playing.
- **What makes a course feel alive** is only decoration: `clouds.gd` (drifting clouds as many as the live cloud cover, lit by the sun's place), `sunbeams.gd`, `wildlife.gd` (flocks, pond birds, butterflies, loose leaves), `undergrowth.gd` (reeds, flowers, desert plants) and `company.gd` (groups on nearby holes, carts, clubhouse). It keeps metres away from every line of play (`Scatter.from_play`), moves in shaders instead of scripts where it can, and thins out or goes on lower quality. Never use `TIME` in the sky shader: its reflections would be worked out again every frame.
- **Seasons**: `TimeOfYear.at` works out autumn colour, bare trees, spring growth and brown grass from the date and the course's latitude, longitude, height and climate, so every phone in a round agrees. They are the global parameters `course_season` and `course_evergreen`; the shaders do the rest, and winter trees use their own `*_bare` leaf pictures. Greens stay green, and nothing about how the ball plays changes. Set `CourseView.date` to look at another day.
- **Crowd**: `crowd_plan.gd` places grandstands, ropes and at most 330 people around the last two greens of a round and the ninth of a full one, only on rough and at least 14 m from every line of play. `crowd.gd` draws them and turns round events into hush, applause, cheers and groans (`audio/crowd_sound.gd`), so guests see the same without anything extra being sent. The people have no skeleton: each point carries its place in four poses and `crowd.gdshader` mixes them. No crowd on low quality, in practice modes, at night or in bad weather. They cost about 20,000 to 60,000 triangles and 35 draw calls. On high quality the farthest ring of grass blades makes way for them (`CourseView._set_grass`), so most closing greens end up lighter than without a crowd. Godot counts a `MultiMesh` as one copy if its mesh was imported with "Generate LODs" on, so keep that off or the measured cost is wrong.
- **Light** comes from one table in `render/sky_light.gd`. It keeps night and storms bright enough to play on a TV in a lit room; don't make them darker for realism.
- **Never draw what nobody sees**: a screen with `UiScreen.opaque` set (a solid `backing()` does it) switches the course off behind it, and `PerformanceGuard.watch` drops to 30 frames a second when nothing has moved or been touched for 5 seconds. The course is drawn at most 1080 lines high (`CourseView.MOST_LINES`).
- **Shadows cost more than anything else** in dense woods, so check the look and the cost together when changing them in `sky_light.gd`.
- **Working on a course in the background**: give loading jobs high priority, or Godot runs them on a third of the cores, and read packed arrays through a local variable, because threads that share one through an object hold each other up.
- **Pictures on things that only stand around** (clubhouse, bench, cart) are limited to 512 pixels in their import settings. `exclude_filter` in `export_presets.cfg` leaves out models the game doesn't place yet.
- Set `CourseView.set_quality` levels by lowering density, shadow distance and 3D resolution, in that order.
