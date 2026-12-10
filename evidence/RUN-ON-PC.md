# Commands to run on Po's PC (from Duet's cloud session)

These are the steps that need the game files, bake output or the exe. Run
them in order in PowerShell, then push the listed outputs to the
`claude/island-map-tasks` branch (or main, either works) so Duet can read them.

No step here is a full island bake. Every exe, export and bake has a hard
timeout and kills only the process it started.

## 0. Once per session

```powershell
$Repo    = '<your turf-editor clone>'          # the Projects folder clone
$Scratch = '<SCRATCH>'                         # AIScratch\turf-editor, as in HANDOFF.md
git -C $Repo fetch origin
```

## 1. Task 1: shape-fix after-shots (runtime from main, so no trees yet)

The before and after bakes are already in `$Scratch\shape-fix\before` and
`\after`. Both get the same exe built from main, so the shots differ only by
bake. The probe now has four more views (both pinned shells, the glass tower).

```powershell
git -C $Repo switch claude/island-map-tasks
Copy-Item "$Repo\evidence\2026-12-10-shape-fix\shape_probe.gd", "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" "$Scratch\shape-fix\" -Force
git -C $Repo switch --detach origin/main
& "$Repo\evidence\gate\export.ps1" -Out "$Scratch\shape-fix\after\build\TURF.exe"
Copy-Item "$Scratch\shape-fix\after\build" "$Scratch\shape-fix\before\" -Recurse -Force
& "$Scratch\shape-fix\run_shape.ps1" -Exe "$Scratch\shape-fix\before\build\TURF.exe" -Out "$Scratch\shape-fix\shots-before2"
& "$Scratch\shape-fix\run_shape.ps1" -Exe "$Scratch\shape-fix\after\build\TURF.exe"  -Out "$Scratch\shape-fix\shots-after"
git -C $Repo switch claude/island-map-tasks
```

**Push back:** `shots-after\` (all PNGs + `shape_probe.log`, `stderr.log`) to
`evidence/2026-12-10-shape-fix/shots-after/`, and from `shots-before2\` the
four new views (`shell_downtown_z4`, `shell_marina_z4`, `glass_tower_z6`,
`glass_tower_z6_w`) plus its log to `evidence/2026-12-10-shape-fix/shots-before/`.
Both logs should end `SHAPE DONE` with every view `settled=true`.

## 2. Task 2: trees and props (branch code)

### 2a. Build the baker from the branch and bake a small Seashell patch

This patch is only so Seashell has detail nodes (and trees) to shoot. It also
logs which sky shells the 40 m rule drops (task 1 check).

```powershell
cd "$Repo\tools\airport-map"; cargo test --release; cargo build --release; cd $Repo
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$Scratch\trees\seashell" -Region '1700,300,2100,620' -TimeoutMin 60
```

### 2b. Before-shots with today's exe (no trees)

```powershell
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\exe\build\TURF.exe" -Out "$Scratch\trees\shots-before" -Probe "$Repo\evidence\2026-12-10-trees\trees_probe.gd"
```

### 2c. Export the branch exe (this is the one the desktop shortcut opens), ship foliage.bin, after-shots

`foliage.bin` is built from your game by `tools/map3d-foliage.gd`; copy the
one in the repo's `map3d\island` (copy only, the folder stays untouched).

```powershell
& "$Repo\evidence\gate\export.ps1" -Out "$Scratch\exe\build\TURF.exe"
(Get-Item "$Scratch\exe\build\TURF.exe").LastWriteTime
Copy-Item "$Repo\map3d\island\foliage.bin" "$Scratch\exe\map3d\island\" -Force
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\exe\build\TURF.exe" -Out "$Scratch\trees\shots-after" -Probe "$Repo\evidence\2026-12-10-trees\trees_probe.gd"
# Seashell detail lives in the patch bake: same exe beside that data.
Copy-Item "$Scratch\exe\build" "$Scratch\trees\seashell\" -Recurse -Force
Copy-Item "$Repo\map3d\island\foliage.bin" "$Scratch\trees\seashell\map3d\island\" -Force
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\trees\seashell\build\TURF.exe" -Out "$Scratch\trees\shots-after-seashell" -Probe "$Repo\evidence\2026-12-10-trees\trees_probe.gd"
```

### 2d. Step-1 gate on the new exe (5 reps)

```powershell
& "$Repo\evidence\gate\run_probe.ps1" -Probe "$Repo\evidence\gate\step1_probe.gd" -Out "$Scratch\trees\gate" -Extra @('5')
```

**Push back** to `evidence/2026-12-10-trees/`:
- `bake.log` and the printed lines from 2a (the `sky shells excluded` line matters)
- `shots-before\`, `shots-after\`, `shots-after-seashell\` (PNGs + logs; the
  logs' `FOLIAGE` lines give plant triangles per view)
- everything the gate wrote to `$Scratch\trees\gate\` except images over 5 MB
- the exe LastWriteTime printed in 2c, and whether the desktop TURF shortcut
  opens that exe

Pass for task 2: trees and props in the after-shots at the park and Seashell,
and the gate at hole_frames 0, pops 0, p95 near 17 ms, VRAM noted against 4,668 MB.
If the export prints a `SCRIPT ERROR` or `Parse Error`, push `export.log` and stop there.

## 3. Task 3, round 1: overpass streets, pools, plants and hydrants, coarse blocks

Branch commits since section 2: two-layer road pixels (street under
overpasses), pool and fountain water, potted plants, dead palms, driftwood,
tall grass and hydrants, and small buildings kept as simple blocks on the
coarse levels. This round bakes the same two patches as before so the shots
line up with sections 1 and 2.

### 3a. Pull, test, build

```powershell
git -C $Repo switch claude/island-map-tasks; git -C $Repo pull
cd "$Repo\tools\airport-map"; cargo test --release; cargo build --release; cd $Repo
```

### 3b. Re-pull the pool and fountain resources

Only resources holding pool, fountain or pond water are re-extracted. `$Game`
and `$Sixng` are the same game folder and sixng.exe the normal ingest uses.

```powershell
& "$Repo\evidence\gate\ingest_water.ps1" -Game '<game folder>' -Sixng '<sixng.exe>' -Out "$Scratch\task3" -TimeoutMin 60
```

### 3c. Patch bake: downtown and Seashell together

```powershell
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$Scratch\task3\patch" -Region '-700,-950,0,-100','1700,300,2100,620' -TimeoutMin 90
```

### 3d. Export the branch exe, then shots on the patch data

```powershell
& "$Repo\evidence\gate\export.ps1" -Out "$Scratch\exe\build\TURF.exe"
Copy-Item "$Scratch\exe\build" "$Scratch\task3\patch\" -Recurse -Force
Copy-Item "$Repo\map3d\island\foliage.bin" "$Scratch\task3\patch\map3d\island\" -Force
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\task3\patch\build\TURF.exe" -Out "$Scratch\task3\shots-shape"
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\task3\patch\build\TURF.exe" -Out "$Scratch\task3\shots-trees" -Probe "$Repo\evidence\2026-12-10-trees\trees_probe.gd"
```

### 3e. Step-1 gate on the new exe (5 reps)

```powershell
& "$Repo\evidence\gate\run_probe.ps1" -Probe "$Repo\evidence\gate\step1_probe.gd" -Out "$Scratch\task3\gate" -Extra @('5')
```

**Push back** to `evidence/2026-12-10-task3/`:
- `ingest.log` and `ingest.log.err` from 3b (the `re-pulled for pool and fountain water` and `MAP-3D INGEST` lines matter)
- from 3c: `bake.log`, `bake.log.err`, and `map3d\island\manifest.json` and
  `reconciliation.json` (the json files only, no mesh data). The bake log's
  `map3d scenery census` lines tell me which plant names still have no stand-in, and the
  `map3d vehicle census` lines show what parked cars and planes can be placed from.
- `shots-shape\` and `shots-trees\` (PNGs + logs)
- the gate folder as in 2d (images under 5 MB)
- `cargo test` pass count, and any `SCRIPT ERROR` or `Parse Error` from the export
  (if there is one, push `export.log` and stop there: the hydrant and driftwood
  script was written without a Godot to check it)

From the manifest I pick the nodes with the most pool water and blocks, and
send a short round 2 of shots aimed at them.
