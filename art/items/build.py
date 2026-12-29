"""Rebuild the item models: python art/items/build.py [name ...]    e.g. clubs ball
Set DRAFT=1 for quick, low quality pictures while changing a shape."""
import importlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
GROUPS = ("ball", "clubs", "green", "furniture", "bridge", "cart", "clubhouse", "range", "grandstand")

# Godot fills in the rest of the import settings when it first sees the model.
SETTINGS = """[remap]

importer="scene"
type="PackedScene"

[params]

meshes/generate_lods=false
import_script/path="res://assets/items/item_import.gd"
gltf/embedded_image_handling=1
"""
# Godot's default keeps pictures uncompressed until someone opens them in its editor, which never
# happens here, so ask for the phone's own compression (ASTC) from the start.
PICTURE_SETTINGS = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=true
compress/normal_map={normal}
mipmaps/generate=true
detect_3d/compress_to=0
"""


def main():
    import bake
    for name in sys.argv[1:] or GROUPS:
        importlib.import_module(name).build()
        for glb in bake.OUT.glob("*.glb"):
            unpack(glb)


def unpack(glb):
    """Save the pictures inside a model beside it, named as Godot expects, with our settings."""
    settings = Path(f"{glb}.import")
    if not settings.exists():
        settings.write_text(SETTINGS)
    data = glb.read_bytes()
    start = 20 + int.from_bytes(data[12:16], "little")
    about = json.loads(data[20:start])
    for image in about.get("images", ()):
        view = about["bufferViews"][image["bufferView"]]
        first = start + 8 + view.get("byteOffset", 0)
        picture = glb.with_name(f"{glb.stem}_{image['name']}.jpg")
        picture.write_bytes(data[first:first + view["byteLength"]])
        settings = Path(f"{picture}.import")
        if not settings.exists():
            settings.write_text(PICTURE_SETTINGS.format(normal=1 if image["name"].endswith("normal") else 2))


if __name__ == "__main__":
    main()
