# Offline test runner (no Studio)

For cloud sessions and quick checks without Roblox Studio. Needs the `luau` CLI
(https://github.com/luau-lang/luau/releases).

```sh
# Run one of the Studio test modules (they return a function that returns true on success)
python3 tools/offline/bundle.py . ServerScriptService.Server.Tests.BuildTests /tmp/run.luau && luau /tmp/run.luau

# BuildService with fake DataService/EconomyService/GarageService (place, move, paint, delete,
# refunds, fill, undo/redo, lift slots, wall dependants)
python3 tools/offline/bundle.py . ServerScriptService.Server.Tests.BuildTests /tmp/run.luau --extra tools/offline/BuildServiceOffline.luau && luau /tmp/run.luau

# DataService with a fake ProfileStore (load, migration, repair, newer-data refusal, load failure,
# exactly-once receipts)
python3 tools/offline/bundle.py . ServerScriptService.Server.Tests.DataTests /tmp/run.luau --extra tools/offline/DataServiceOffline.luau && luau /tmp/run.luau
```

`bundle.py` turns every module under `src/shared` and `src/server` into one file with tiny
stand-ins for `game`, `Color3`, `Vector3`, `Enum`, `task` and `Random`. Only pure modules work;
anything that builds Instances needs Studio.
