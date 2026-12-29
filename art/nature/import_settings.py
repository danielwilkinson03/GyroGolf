"""Sets how Godot imports the nature files (compression, texture arrays, no automatic detail levels).

    python art/nature/import_settings.py      # after tools/test.sh or an editor has created the .import files
"""
import glob
import re

from common import OUT, os


def edit(path: str, values: dict, importer=None) -> None:
    if importer:                                    # a different importer starts from its own defaults
        text = f'[remap]\n\nimporter="{importer}"\ntype="CompressedTexture2DArray"\n\n[deps]\n\nsource_file="res://{os.path.relpath(path[:-7], os.path.dirname(os.path.dirname(OUT)))}"\n\n[params]\n\n'
        text += "".join(f"{k}={v}\n" for k, v in values.items())
    else:
        with open(path) as f:
            text = f.read()
        for k, v in values.items():
            line = f"{k}={v}"
            text, n = re.subn(rf"^{re.escape(k)}=.*$", line, text, flags=re.M)
            if not n:
                text = text.rstrip("\n") + "\n" + line + "\n"
    with open(path, "w") as f:
        f.write(text)


COMPRESSED = {"compress/mode": 2, "compress/high_quality": "true", "mipmaps/generate": "true", "detect_3d/compress_to": 0}
for f in glob.glob(f"{OUT}/*_albedo.*g") + glob.glob(f"{OUT}/*_normal.*g"):
    if os.path.basename(f).startswith(("ground", "impostor")):
        continue
    edit(f + ".import", COMPRESSED | {"compress/normal_map": 1 if "_normal" in f else 2})
edit(f"{OUT}/clouds.png.import", COMPRESSED | {"compress/normal_map": 2, "process/fix_alpha_border": "false"})
for name, rows in (("ground_albedo.jpg", 7), ("ground_detail.jpg", 7), ("impostor_albedo.png", 18), ("impostor_normal.jpg", 18)):
    edit(f"{OUT}/{name}.import", {"compress/mode": 2, "compress/high_quality": "true", "compress/lossy_quality": 0.7, "compress/hdr_compression": 1,
                                  "compress/channel_pack": 0, "mipmaps/generate": "true", "mipmaps/limit": -1,
                                  "slices/horizontal": 1, "slices/vertical": rows}, "2d_array_texture")
edit(f"{OUT}/noise.png.import", {"compress/mode": 0, "mipmaps/generate": "true", "detect_3d/compress_to": 0})
for f in glob.glob(f"{OUT}/sky/*.jpg"):             # block compression would show as bands in a clear sky
    edit(f + ".import", {"compress/mode": 1, "compress/lossy_quality": 0.92, "mipmaps/generate": "false", "detect_3d/compress_to": 0})
for f in glob.glob(f"{OUT}/*.glb"):
    edit(f + ".import", {"meshes/generate_lods": "false", "meshes/create_shadow_meshes": "false", "meshes/light_baking": 0, "animation/import": "false"})
