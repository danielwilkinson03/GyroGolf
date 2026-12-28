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

The golfer (`game/assets/golfer/`) starts from **MakeHuman** data (body shape, skins, hair, eyes, shoes, shirt and
trousers), licensed **CC0 1.0 Universal**: http://www.makehumancommunity.org. `art/golfer/sources.py` downloads fixed
versions of the two packages that carry it, `anny` 0.6.2 on PyPI (only its CC0 `data/mpfb2` folder) and `ara3d-data`
1.4.0 on npm (only its MakeHuman files, none of its motion capture). The cap, belt, glove and every animation were made
for this game by the scripts in `art/golfer/`.

The typefaces in `game/ui/fonts/` are **Barlow** and **Barlow Condensed**, © 2017 The Barlow Project
Authors, SIL Open Font License 1.1 (`game/ui/fonts/OFL.txt`): https://github.com/jpt/barlow

Course layouts come from OpenStreetMap (© OpenStreetMap contributors, ODbL); elevation from the
AWS Terrain Tiles open dataset.

Weather comes from Open-Meteo (https://open-meteo.com), licensed CC BY 4.0: the app must credit it.
Its free service is for non-commercial use only, so no ads or subscriptions.
