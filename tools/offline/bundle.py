# Bundles (Junkyard Flip offline tests) the repo's Luau modules into one file runnable by the plain `luau` CLI, with tiny Roblox stubs.
import os, re, sys, json
root = sys.argv[1]; entry = sys.argv[2]; out = sys.argv[3]
extra = sys.argv[5] if len(sys.argv) > 5 and sys.argv[4] == "--extra" else None
mounts = {"src/shared": ["ReplicatedStorage", "Shared"], "src/server": ["ServerScriptService", "Server"]}
mods = {}
for rel, path in mounts.items():
    base = os.path.join(root, rel)
    for d, _, files in os.walk(base):
        for f in files:
            if not f.endswith(".luau") or f.startswith("init."):
                continue
            p = os.path.join(d, f)
            parts = path + os.path.relpath(p, base)[:-5].split(os.sep)
            src = open(p).read()
            src = re.sub(r"^export type", "type", src, flags=re.M)
            src = src.replace("--!strict", "")
            mods[".".join(parts)] = src
pre = open(os.path.join(os.path.dirname(__file__), "prelude.luau")).read()
body = [pre]
for k, src in mods.items():
    body.append(f"__defs[{json.dumps(k)}] = function(script)\n{src}\nend\n")
if extra:
    body.append("local __extra = (function()\n" + open(extra).read() + "\nend)()\nif __extra and not __extra() then error('OFFLINE CHECKS FAILED') end\n")
body.append(f"local fn = __require(__node({json.dumps(entry)}))\nlocal ok = fn()\nif not ok then error('TESTS FAILED') end\nprint('ALL OK')\n")
open(out, "w").write("\n".join(body))
