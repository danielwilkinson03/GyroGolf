# Third-party assets

The course (`game/assets/nature/`) is modelled and baked by the Blender scripts in `art/nature/`. The leaf clusters,
bark, ground pictures and skies are derived from **Poly Haven** assets, licensed **CC0 1.0 Universal** (public domain):
https://polyhaven.com/license. Each asset's page is `https://polyhaven.com/a/<name>`. Tree shapes, palm leaves, grass
blades, mown turf and noise are made by the scripts alone.

| Used for | Poly Haven asset |
|---|---|
| Leaf clusters | `tree_small_02`, `island_tree_01`, `fir_tree_01`, `pine_tree_01` |
| Bark | `bark_brown_02`, `pine_bark`, `palm_tree_bark` |
| Bunker sand, woods floor, paths | `sand_01`, `forest_leaves_03`, `forrest_ground_01`, `gravel_concrete` |
| Clear and partly cloudy skies | `kloofendal_43d_clear_puresky`, `kloofendal_48d_partly_cloudy_puresky`, `syferfontein_18d_clear_puresky`, `table_mountain_1_puresky` |
| Overcast and storm skies | `kloofendal_overcast_puresky`, `overcast_soil_puresky` |
| Sunset, dusk and night skies | `qwantani_sunset_puresky`, `kloppenheim_06_puresky`, `qwantani_dusk_2_puresky`, `qwantani_moonrise_puresky` |

## Golfer

The golfers (`game/assets/golfer/`) start from **MakeHuman** data (body shape, skins, hair, eyes, shoes, shirt and
trousers), licensed **CC0 1.0 Universal**: http://www.makehumancommunity.org. `art/golfer/sources.py` downloads fixed
versions of the two packages that carry it, `anny` 0.6.2 on PyPI (only its CC0 `data/mpfb2` folder) and `ara3d-data`
1.4.0 on npm (only its MakeHuman files, none of its motion capture). The quiff, wavy, bob
and bun hairstyles in those packages come from MakeHuman's community, also CC0 (by culturalibre, toigo and
rehmanpolanski). The hats, socks, belt, glove and every animation were made
for this game by the scripts in `art/golfer/`.

The spectators (`game/assets/crowd/`) are made from the same MakeHuman data by `art/crowd/people.py`.

## Course items

The models in `game/assets/items/` are original, made by the scripts in `art/items/`. Some of their pictures use
**Poly Haven** textures, licensed **CC0 1.0 Universal**: https://polyhaven.com/license

| Used on | Poly Haven asset |
|---|---|
| Bridge | https://polyhaven.com/a/rough_wood |
| Bench, litter bin, tee peg, clubhouse door, ball tray on the driving range | https://polyhaven.com/a/oak_veneer_01 |
| Clubhouse stone | https://polyhaven.com/a/rustic_stone_wall_02 |
| Clubhouse roof | https://polyhaven.com/a/roof_slates_02 |
| Clubhouse terrace | https://polyhaven.com/a/grey_stone_path |

Numbers on the ball and distance posts use Aileron (CC0), the typeface built into Pillow.

## Typefaces

The typefaces in `game/ui/fonts/` are **Barlow** and **Barlow Condensed**, © 2017 The Barlow Project
Authors, SIL Open Font License 1.1 (`game/ui/fonts/OFL.txt`): https://github.com/jpt/barlow

## Course data

Used by every imported course and by the bundled ones in `game/course/builtin/`. Each course file
carries its own credit line, which the app must show.

- **Layouts**: © OpenStreetMap contributors, Open Database License 1.0
  (https://www.openstreetmap.org/copyright). The `.course` files are databases derived from it, so
  they are offered under the same licence, not the licence of the code.
- **Holes of three bundled courses** (Stagg Hill, Wildcat Creek, Indian Hill; `art/courses/`): traced
  from U.S. Geological Survey 3DEP lidar, public domain
  (https://registry.opendata.aws/usgs-lidar/), and from U.S. Department of Agriculture NAIP aerial
  photos served by the U.S. Geological Survey, public domain (https://imagery.nationalmap.gov/).
  Some fairways and tall grass at Wabaunsee Pines come from the same photos. Hole lengths and pars
  checked against scorecards.
- **Corrections to the season's and other famous courses** (`art/courses/fixes/`): tees, bunkers, a fairway and a pond drawn from U.S.
  Department of Agriculture NAIP aerial photos, public domain
  (https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPImagery/ImageServer). Pars and yardages are facts
  from published scorecards; no scorecard or course guide drawing was copied.
- **Tee lengths, handicaps and pars** (`art/courses/cards/`): facts from published scorecards; each file names its source. Those from
  OpenGolfAPI (https://opengolfapi.org), and the scorecards of imported courses, are © OpenStreetMap contributors via OpenGolfAPI,
  Open Database License 1.0.
- **Heights of St Andrews Old Course and The Renaissance Club**: Scottish public sector LiDAR
  (https://registry.opendata.aws/scottish-lidar/), © Crown copyright, Open Government Licence v3.
- **Heights of TPC Toronto**: High Resolution Digital Elevation Model, Natural Resources Canada
  (https://registry.opendata.aws/canelevation-dem/), Open Government Licence - Canada.
- **Heights**: Terrain Tiles on AWS (https://registry.opendata.aws/terrain-tiles/), made from public
  surveys such as USGS 3DEP and the UK Environment Agency's lidar. Credits by source:
  https://github.com/tilezen/joerd/blob/master/docs/attribution.md
- **Trees**: Canopy height maps by Meta and World Resources Institute, CC BY 4.0, imagery © 2016
  Vantor (https://registry.opendata.aws/dataforgood-fb-forests/).

## Sounds

Everything in `game/audio/sounds/` is cut from **Freesound** recordings that their authors released under
**CC0 1.0 Universal** (public domain): https://creativecommons.org/publicdomain/zero/1.0/ . They were fetched from the
copy at https://huggingface.co/datasets/benjamin-paine/freesound-laion-640k, which records each clip's licence.
No credit is required; the authors are listed with thanks. A clip's page is `https://freesound.org/s/<id>/`.

| Used for | Clip | Author | Id |
|---|---|---|---|
| `bird` | 210429 White-throated Sparrow, song close, roof, urban residential, TORONTO 5am | TRP | 616963 |
| `bird` | Song Sparrow song Stratford A 190403 | TRP | 574404 |
| `clap_big` | applause cheer medium crowd ext close outdoor festival performance | kyles | 629852 |
| `clap_big` | R02-06-Medium Crowd Applause | craigsmith | 480682 |
| `clap_small` | R19-34-Golf Crowd Applauds | craigsmith | 479967 |
| `crowd_groan` | Crowd Oooh | (deleted account) | 324890 |
| `crowd_roar` | Medium crowd cheering 02 | misjoc | 400586 |
| `crowd_roar` | Crowd Cheer | FoolBoyMedia | 397434 |
| `cup` | Golf ball in hole | Scottrex05 | 593482 |
| `flag` | metal pole | denalwa | 57918 |
| `land_sand` | ShovelingSand2 | mitchanary | 505168 |
| `land_sand` | OsVaDuThDustThrowThud | The_Sean_ | 340307 |
| `land_tree` | Wooden Branch Hit 1 1 | Joao_Janz | 504459 |
| `land_tree` | grass rustling uncut | Clusman | 543508 |
| `land_tree` | hit - wooden - tree 02 | Anthousai | 406281 |
| `land_turf` | Stone Drop on Grass 3 | dichardson | 570976 |
| `land_turf` | Paver Drop on Grass 1 | dichardson | 570972 |
| `land_turf` | Brick Drop on Grass 1 | dichardson | 570966 |
| `land_water` | Water splash 5 | (deleted account) | 164596 |
| `land_water` | Water splash 6 | (deleted account) | 164595 |
| `land_water` | Water splash 2 | (deleted account) | 164593 |
| `land_water` | Big rock into water at  Spfd Lake | williew705 | 98451 |
| `lie_path` | Concrete Hit  | dslrguide | 321477 |
| `lie_path` | golf ball | Firecat_the_potato_YT | 544365 |
| `lie_rough` | Bush Cut | Kreastricon62 | 327894 |
| `lie_rough`, `land_tree` | old leave whip | bloodymilk | 330646 |
| `lie_rough` | Walking in medium length cut dry grass Ver01 | thewebbster | 422590 |
| `lie_sand`, `land_sand` | 2021-09-01-digging-004 | ilmarikoria | 586185 |
| `lie_turf`, `lie_rough` | Single Rock hit Dirt | worthahep88 | 319222 |
| `lie_turf`, `lie_rough` | Single Rock hit dirt 2 | worthahep88 | 319229 |
| `lie_turf`, `lie_rough` | HEAVY BATTERY THUD IN GRASS | djouppi10 | 150490 |
| `loop_birds` | Morning song birds | HighPeakEmma | 562249 |
| `loop_breeze` | Wind bright trees med white noise slow variability Saint John 190928 | TRP | 574550 |
| `loop_crowd` | Crowd outdoors northern87 | northern87 | 88530 |
| `loop_crickets` | Crickets At Night - Clean sound | Defelozedd94 | 522298 |
| `loop_downpour` | Heavy Rain from Front Porch | timothyd4y | 527500 |
| `loop_gale` | Silencyo CC Wind Mistral Rustling Gusts High Grass | silencyo | 81793 |
| `loop_rain` | Rain on grass pt | Mjeno | 399275 |
| `strike_driver` | Golf 12 | zolopher | 75206 |
| `strike_driver` | Golf 15 | zolopher | 75209 |
| `strike_driver` | Golf 3 | zolopher | 75212 |
| `strike_iron` | Golf 1 | zolopher | 75203 |
| `strike_iron` | Golf 10 | zolopher | 75204 |
| `strike_iron` | Golf 11 | zolopher | 75205 |
| `strike_mishit` | Driver 1 | cheesechrisp | 620196 |
| `strike_putter` | putt | 170129 | 408260 |
| `strike_putter` | Golf Ball Putt | lmbubec | 119451 |
| `strike_wedge` | golf ball hits stereo | fluctuating_frequency | 622415 |
| `strike_wedge`, `strike_mishit` | golf ball hits | fluctuating_frequency | 622414 |
| `strike_wedge` | golf hitting ball | inbeeld | 21877 |
| `strike_wood` | Golf 13 | zolopher | 75207 |
| `strike_wood` | Golf 16 | zolopher | 75210 |
| `strike_wood` | Golf 9 | zolopher | 75218 |
| `thunder` | Thunder | gpag1 | 392485 |
| `thunder` | 180727 Thunder, big claps, weird rolling STRATFORD | TRP | 572428 |
| `ui_* notes` | Marimba - B3 (Marimba hit Outrigger B2 loud 01 | Samulis | 373577 |
| `ui_* notes` | Marimba - F#5 (Marimba hit Outrigger G4 loud 01 | Samulis | 373586 |
| `ui_* notes` | Marimba - B5 (Marimba hit Outrigger B4 loud 01 | Samulis | 373578 |
| `ui_club` | removing golf club from bag | 170129 | 408261 |
| `ui_tap` | Menu Button (Wood) | Bratish | 503273 |
| `ui_tick` | menu click 2 | Tissman | 531851 |
| `whoosh` | R15-01-Golf Swings | craigsmith | 479962 |

## Voices

The caddie and the commentator (`game/audio/voice/`) are not recordings of people. The words are ours, spoken by
**Kokoro-82M** v1.0, a voice model licensed **Apache 2.0** (https://huggingface.co/hexgrad/Kokoro-82M, run from
https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX), with its stock voices `am_michael` and `af_heart`. The model
itself is not in the app. `game/audio/source/make_voices.py` makes every line.

## Music

Everything in `game/audio/music/` comes from the **Free Music Archive**, released by its artists under **CC0 1.0
Universal** (public domain): https://creativecommons.org/publicdomain/zero/1.0/ . The pieces were fetched from the copy at
https://huggingface.co/datasets/Lucasgitguy-co/FMA-CC0-Text-to-Music, which records each one's licence. No credit is
required; the artists are listed with thanks.

| File | Piece | Artist | Free Music Archive id |
|---|---|---|---|
| `music_1` | Waves | Monplaisir | 152647 |
| `music_2` | Packed lunch | TRG Banks | 133438 |
| `music_3` | Free To Use 6 | Monplaisir | 152615 |
| `music_4` | J. S. Bach, Goldberg Variations: Variatio 13 | Kimiko Ishizaka | 65669 |
| `music_5` | Sincere Love | Monplaisir | 152296 |
| `music_6` | Journey with Russ | TRG Banks | 133442 |
| `music_7` | Free To Use 9 | Monplaisir | 152618 |
| `music_8` | Time Gap | Monplaisir | 152297 |

## Data


Weather comes from Open-Meteo (https://open-meteo.com), licensed CC BY 4.0: the app must credit it.
Its free service is for non-commercial use only, so no ads or subscriptions.
