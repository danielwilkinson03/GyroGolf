# Course items

Python scripts that model the clubs, ball, flag and course furniture in Blender and write `game/assets/items/<name>.glb`.

```
python3.13 -m venv ~/.cache/gyrogolf-art/venv
~/.cache/gyrogolf-art/venv/bin/pip install -r art/items/requirements.txt
~/.cache/gyrogolf-art/venv/bin/python art/items/build.py            # everything, about 15 minutes
DRAFT=1 ~/.cache/gyrogolf-art/venv/bin/python art/items/build.py cart   # one group, quick and grainy
```

Then look at the result in the game engine: `source tools/env.sh`, import (`tools/test.sh items` does it), and
`xvfb-run -a "$GODOT" --path game res://tests/item_pictures.tscn -- <out-dir> [name:view:view ...]`.

## What is in a model
- Nodes `lod0`, `lod1`, `lod2`: the same item with less and less detail, one shared material. `item_import.gd` makes them switch by distance; for a `MultiMesh`, take the meshes.
- Metres, front towards -z, origin on the ground. Three exceptions: a **club's** origin is the butt of the grip, with the shaft along +y to the head, face to -z and toe to -x (right-handed); the **ball's** is its centre; the **cup's** and **flagstick's** is the level of the green.
- Club lengths and lies match the golfer's swings (`CLUBS` in `art/golfer/motion.py`), so change both together.
- `flagstick` also has a node `flag`: the cloth, with its own material and uv 0 to 1 from pole to free edge.
- `golf_cart` also has a node `glass`.
- `tee_marker`: tint the white material `tee_marker_paint` for each tee colour.
- A ball on the `tee_peg` has its centre 0.0599 m above the ground.
- `yardage_post` says 150; `yardage_post_100` and `yardage_post_200` are the others.
- `range_sign` is blank: `PracticeScenery` writes the distance on it, in the player's units.
- `bridge` is 6 m long front to back and level with the ground at both ends; its posts reach down into a stream bed.
- `grandstand` has its origin at the middle of its front edge. `game/render/crowd_plan.gd` repeats its sizes to seat people, so change both together.
- `rope` is one post with 3 m of rope towards -z; the game stretches it to reach the next post.

## How it works
`shapes.py` builds meshes, `solid.py` does the soft cast shapes of club heads and the cart body, `nodes.py` turns Python maths into Blender materials, `stuff.py` has the shared materials, `bake.py` flattens each item into one set of pictures and makes the detail levels, `tiled.py` does the same job for big things with repeating textures.
