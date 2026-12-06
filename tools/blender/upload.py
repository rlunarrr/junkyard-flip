"""Upload one FBX to Roblox as a Model asset via the Open Cloud Assets API.

    python tools/blender/upload.py assets/meshes/<asset>.fbx [more.fbx ...]

* Reads the API key only from the ROBLOX_API_KEY environment variable (process
  env first, then the Windows *user* env). The key is never printed or saved.
* POST https://apis.roblox.com/assets/v1/assets (multipart: request + fileContent)
  then polls GET https://apis.roblox.com/assets/v1/operations/{id} until done.
* Records { assetId, meshes, ... } in assets/mesh_assets.json keyed by the FBX stem (= asset
  name), then rewrites assets/mesh_manifest.json (manifest.py).

The key needs the "assets" API system with Read and Write
(asset:read / asset:write) for the creator below.
"""

import argparse
import datetime
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid

API = "https://apis.roblox.com/assets/v1"
CREATOR_USER_ID = "2330033756"
REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RECORD = os.path.join(REPO_ROOT, "assets", "mesh_assets.json")


def api_key():
    key = os.environ.get("ROBLOX_API_KEY")
    if not key and sys.platform == "win32":
        import winreg
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment") as k:
                key, _ = winreg.QueryValueEx(k, "ROBLOX_API_KEY")
        except OSError:
            key = None
    if not key:
        sys.exit("ROBLOX_API_KEY is not set")
    return key.strip()


def request(method, url, key, body=None, content_type=None):
    req = urllib.request.Request(url, data=body, method=method)
    req.add_header("x-api-key", key)
    if content_type:
        req.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        text = e.read().decode("utf-8", "replace")
        try:
            return e.code, json.loads(text)
        except ValueError:
            return e.code, {"raw": text}


def multipart(fields, file_field, file_name, file_bytes, file_type):
    boundary = uuid.uuid4().hex
    out = bytearray()
    for name, value in fields.items():
        out += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n"
                f"{value}\r\n").encode()
    out += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"{file_field}\"; "
            f"filename=\"{file_name}\"\r\nContent-Type: {file_type}\r\n\r\n").encode()
    out += file_bytes + f"\r\n--{boundary}--\r\n".encode()
    return bytes(out), f"multipart/form-data; boundary={boundary}"


def record(stem, entry):
    data = {}
    if os.path.exists(RECORD):
        with open(RECORD, encoding="utf-8") as f:
            data = json.load(f)
    info_path = os.path.join(REPO_ROOT, "assets", "meshes", f"{stem}.json")
    if os.path.exists(info_path):
        with open(info_path, encoding="utf-8") as f:
            entry["meshes"] = sorted(json.load(f)["meshes"])
    data[stem] = entry
    with open(RECORD, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, indent=2, sort_keys=True)
        f.write("\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("fbx", nargs="+")
    ap.add_argument("--timeout", type=int, default=300)
    args = ap.parse_args()
    failed = 0
    for path in args.fbx:
        try:
            upload_one(path, args.timeout)
        except SystemExit as e:
            failed += 1
            print(f"FAILED {path}: {e}")
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import manifest
    manifest.write()
    if failed:
        sys.exit(f"{failed} upload(s) failed")


def create_asset(path, asset_type, content_type, display_name, description, timeout):
    """POST one file to the Assets API and poll the operation. Returns the Asset dict."""
    with open(path, "rb") as f:
        blob = f.read()
    if len(blob) > 20 * 1024 * 1024:
        sys.exit(f"{path} is over the 20 MB per-upload limit")
    req_json = json.dumps({
        "assetType": asset_type,
        "displayName": display_name[:50],
        "description": description,
        "creationContext": {"creator": {"userId": CREATOR_USER_ID}},
    })
    body, ctype = multipart({"request": req_json}, "fileContent", os.path.basename(path), blob, content_type)
    key = api_key()
    for attempt in range(5):
        status, resp = request("POST", f"{API}/assets", key, body, ctype)
        if status != 429:
            break
        time.sleep(5 * (attempt + 1))
    if status >= 300 or "path" not in resp:
        print(f"create {os.path.basename(path)}: HTTP {status}")
        print(json.dumps(resp, indent=2))
        sys.exit(f"create failed (HTTP {status})")
    op_id = resp["path"].split("/")[-1]
    deadline = time.time() + timeout
    delay = 1.0
    while True:
        status, op = request("GET", f"{API}/operations/{op_id}", key)
        if status >= 300 and status != 429:
            print(json.dumps(op, indent=2))
            sys.exit(f"poll failed (HTTP {status})")
        if op.get("done"):
            break
        if time.time() > deadline:
            sys.exit(f"operation {op_id} not done after {timeout}s")
        time.sleep(delay)
        delay = min(delay * 1.5, 10)
    if "error" in op or "response" not in op:
        print(json.dumps(op, indent=2))
        sys.exit("operation returned an error")
    return op["response"]


def upload_one(fbx, timeout):
    stem = os.path.splitext(os.path.basename(fbx))[0]
    info_path = os.path.join(REPO_ROOT, "assets", "meshes", f"{stem}.json")
    textures = {}
    if os.path.exists(info_path):
        with open(info_path, encoding="utf-8") as f:
            for m, rel in (json.load(f).get("textures") or {}).items():
                img = create_asset(os.path.join(REPO_ROOT, rel), "Image", "image/png",
                                   f"JF_{stem}_{m}", f"Junkyard Flip {m} for {stem}", timeout)
                textures[m] = img.get("assetId")
                print(f"IMAGE {stem} {m} {textures[m]}")
    asset = create_asset(fbx, "Model", "model/fbx", f"JunkyardFlip_{stem}",
                         f"Junkyard Flip mesh: {stem} (generated by tools/blender)", timeout)
    asset_id = asset.get("assetId")
    entry = {
        "assetId": asset_id,
        "assetType": asset.get("assetType"),
        "displayName": asset.get("displayName"),
        "fbx": os.path.relpath(os.path.abspath(fbx), REPO_ROOT).replace("\\", "/"),
        "moderationState": (asset.get("moderationResult") or {}).get("moderationState"),
        "revisionId": asset.get("revisionId"),
        "textures": textures,
        "uploadedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    }
    record(stem, entry)
    print(f"ASSET {stem} {asset_id} ({entry['moderationState']})")

if __name__ == "__main__":
    main()
