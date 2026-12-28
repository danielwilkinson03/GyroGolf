# Third-party assets

All textures in `game/assets/textures/` are derived from **ambientCG** materials, licensed
**CC0 1.0 Universal** (public domain): https://ambientcg.com — https://docs.ambientcg.com/license/

| File(s) | ambientCG asset |
|---|---|
| `fairway_*` (fairways, greens, fringe) | Grass005 |
| `rough_*` | Grass004 |
| `forest_*` (woods floor, deep rough) | Ground037 |
| `sand_*` (bunkers) | Ground054 |
| `bark_*` | Bark012 |
| `leaves_broad.png` (leaf clusters composed by a script in the old game) | LeafSet024 |
| `leaves_conifer.png` | LeafSet019 |

The typefaces in `game/ui/fonts/` are **Barlow** and **Barlow Condensed**, © 2017 The Barlow Project
Authors, SIL Open Font License 1.1 (`game/ui/fonts/OFL.txt`): https://github.com/jpt/barlow

## Course data

Used by every imported course and by the bundled ones in `game/course/builtin/`. Each course file
carries its own credit line, which the app must show.

- **Layouts**: © OpenStreetMap contributors, Open Database License 1.0
  (https://www.openstreetmap.org/copyright). The `.course` files are databases derived from it, so
  they are offered under the same licence, not the licence of the code.
- **Heights**: Terrain Tiles on AWS (https://registry.opendata.aws/terrain-tiles/), made from public
  surveys such as USGS 3DEP and the UK Environment Agency's lidar. Credits by source:
  https://github.com/tilezen/joerd/blob/master/docs/attribution.md
- **Trees**: Canopy height maps by Meta and World Resources Institute, CC BY 4.0, imagery © 2016
  Vantor (https://registry.opendata.aws/dataforgood-fb-forests/).

Weather comes from Open-Meteo (https://open-meteo.com), licensed CC BY 4.0: the app must credit it.
Its free service is for non-commercial use only, so no ads or subscriptions.
