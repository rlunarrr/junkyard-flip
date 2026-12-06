# Junkyard Flip

Co-op Roblox game: scavenge parts, rebuild vehicles, flip them for profit. Better with your crew.

Current phase: **prototype stage A (graybox)**. See `src/docs/DEVLOG.txt` for status and `src/docs/SYSTEM_MAP.txt` to find any system.

## First-time setup

Tools are pinned in `rokit.toml` (Rojo, Wally, StyLua, Selene). From this folder:

```powershell
rokit install
wally install
```

`wally install` puts ProfileStore in `ServerPackages/` (not committed; rerun it after cloning).

## Daily work

1. `rojo serve`
2. In Roblox Studio, open the Dev place, then Plugins → Rojo → **Connect**.
3. Edit code in VS Code; changes sync live. Press Play to test.

Build a place file from scratch: `rojo build -o JunkyardFlip.rbxlx`

## Rules (from the plan, section 2)

- The server decides everything that matters. The client only shows things and sends requests.
- Every tunable number lives in `src/shared/Config/`, never in game logic.
- `--!strict` and a header comment in every script.
- Update `SYSTEM_MAP.txt` and `DEVLOG.txt` with every change that adds, moves or renames something.
- Format with `stylua src`, lint with `selene src`.
