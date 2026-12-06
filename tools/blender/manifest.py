"""Write assets/mesh_manifest.json from assets/meshes/*.json and assets/mesh_assets.json.

    python tools/blender/manifest.py

Shape (sorted keys, 2-space indent), synced into the game as ReplicatedStorage.MeshManifest:
{ "<asset>": { "assetId": "<id or ''>", "pivot": "<text>",
               "textures": { "ColorMap" | "NormalMap" | "RoughnessMap" | "MetalnessMap": "<image id>" },
               "meshes": { "<Mesh>": { "role", "color" [r,g,b], "material", "transparency",
                                       "center" [x,y,z], "size" [x,y,z], "surfaceAppearance" bool } } } }
"surfaceAppearance": true means the MeshPart gets a SurfaceAppearance built from the asset's
four texture ids, with SurfaceAppearance.Color = "color" (the maps are near-neutral).
centre and size are studs in Roblox space relative to the asset pivot.
"""

import glob
import json
import os

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MESH_DIR = os.path.join(REPO, "assets", "meshes")
RECORD = os.path.join(REPO, "assets", "mesh_assets.json")
OUT = os.path.join(REPO, "assets", "mesh_manifest.json")
KEYS = ("role", "color", "material", "transparency", "center", "size", "surfaceAppearance")


def write():
    uploads = {}
    if os.path.exists(RECORD):
        with open(RECORD, encoding="utf-8") as f:
            uploads = json.load(f)
    manifest = {}
    for path in sorted(glob.glob(os.path.join(MESH_DIR, "*.json"))):
        with open(path, encoding="utf-8") as f:
            info = json.load(f)
        name = info["asset"]
        manifest[name] = {
            "assetId": str(uploads.get(name, {}).get("assetId") or ""),
            "pivot": info["pivot"],
            "textures": {m: str(i) for m, i in (uploads.get(name, {}).get("textures") or {}).items()},
            "meshes": {m: {k: d.get(k, False) for k in KEYS} for m, d in info["meshes"].items()},
        }
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2, sort_keys=True)
        f.write("\n")
    return manifest


if __name__ == "__main__":
    m = write()
    print(f"wrote {OUT}: {len(m)} assets, {sum(1 for a in m.values() if a['assetId'])} uploaded")
