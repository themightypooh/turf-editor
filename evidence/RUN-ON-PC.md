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

## 3. Task 3, round 1: overpass streets, pools, plants and hydrants, coarse blocks, sharp ground

Branch commits since section 2: two-layer road pixels (street under
overpasses), pool and fountain water, potted plants, dead palms, driftwood,
tall grass and hydrants, small buildings kept as simple blocks on the coarse
levels, a slower eased level swap, a closer island zoom-out, and sharp ground
(level 2 at 8 px/m, every level BC7 in a zstd container, `.gbc7` in place of
`.webp`). This round bakes the same two patches as before so the shots line
up with sections 1 and 2.

3a already passed on ded0ca2 (40 tests); rerun it for the newer commits.

### 3a. Pull, test, build

```powershell
git -C $Repo switch claude/island-map-tasks; git -C $Repo pull
cd "$Repo\tools\airport-map"; cargo test --release; cargo build --release; cd $Repo
```

### 3b. Full TMC4 re-pull (pools and fountains ride along)

Decision on the stop at 3b (evidence/2026-12-10-task3/RUN-RESULTS.md): run
the full re-pull. The final bake needs every cache file at TMC4 anyway (the
glass fix), so this time is spent once, and every test bake from here on
reads the same cache the final bake will. Files already rewritten before the
stop are skipped, so it picks up where it stopped. Timeout raised to 150 min.

```powershell
& "$Repo\evidence\gate\ingest_water.ps1" -Game '<game folder>' -Sixng '<sixng.exe>' -Out "$Scratch\task3" -TimeoutMin 150
```

If it hits the timeout, run the same line again: it resumes. Push
`ingest.log` (and `.err`) once it ends with `MAP-3D INGEST`.

### 3c. Patch bake: downtown and Seashell together

Level 2 ground is now four times the pixels, so this bake runs longer than
section 2's; the timeout is 120 min.

```powershell
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$Scratch\task3\patch" -Region '-700,-950,0,-100','1700,300,2100,620' -TimeoutMin 120
```

### 3d. Export the branch exe, then shots on the patch data

```powershell
& "$Repo\evidence\gate\export.ps1" -Out "$Scratch\exe\build\TURF.exe"
Copy-Item "$Scratch\exe\build" "$Scratch\task3\patch\" -Recurse -Force
Copy-Item "$Repo\map3d\island\foliage.bin" "$Scratch\task3\patch\map3d\island\" -Force
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\task3\patch\build\TURF.exe" -Out "$Scratch\task3\shots-shape"
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\task3\patch\build\TURF.exe" -Out "$Scratch\task3\shots-trees" -Probe "$Repo\evidence\2026-12-10-trees\trees_probe.gd"
```

### 3e. Gate and ground memory: same new exe, old WebP ground vs new BC7 ground

The first run uses section 1's downtown patch (WebP ground) as the baseline,
the second this round's patch (BC7). The gate path is downtown, so both load
the same nodes there. The old exe's own data folder is not touched.

```powershell
New-Item -ItemType Directory -Force "$Scratch\task3\webp" | Out-Null
Copy-Item "$Scratch\shape-fix\after\map3d" "$Scratch\task3\webp\" -Recurse -Force
Copy-Item "$Scratch\exe\build" "$Scratch\task3\webp\" -Recurse -Force
Copy-Item "$Repo\map3d\island\foliage.bin" "$Scratch\task3\webp\map3d\island\" -Force
& "$Repo\evidence\gate\run_probe.ps1" -Exe "$Scratch\task3\webp\build\TURF.exe" -Probe "$Repo\evidence\gate\step1_probe.gd" -Out "$Scratch\task3\gate-webp" -Extra @('5')
& "$Repo\evidence\gate\run_probe.ps1" -Exe "$Scratch\task3\patch\build\TURF.exe" -Probe "$Repo\evidence\gate\step1_probe.gd" -Out "$Scratch\task3\gate-bc7" -Extra @('5')
"webp L2: " + ((Get-ChildItem "$Scratch\task3\webp\map3d\island\2_*.webp" | Measure-Object Length -Sum).Sum) + " bytes in " + (Get-ChildItem "$Scratch\task3\webp\map3d\island\2_*.webp").Count + " files"
"bc7 L2:  " + ((Get-ChildItem "$Scratch\task3\patch\map3d\island\2_*.gbc7" | Measure-Object Length -Sum).Sum) + " bytes in " + (Get-ChildItem "$Scratch\task3\patch\map3d\island\2_*.gbc7").Count + " files"
```

**Push back** to `evidence/2026-12-10-task3/`:
- `ingest.log` and `ingest.log.err` from 3b
- from 3c: `bake.log`, `bake.log.err`, and `map3d\island\manifest.json` and
  `reconciliation.json` (the json files only, no mesh or ground data). The
  bake log's `map3d scenery census` lines tell me which plant names still
  have no stand-in, and the `map3d vehicle census` lines show what parked
  cars and planes can be placed from.
- `shots-shape\` and `shots-trees\` (PNGs + logs)
- `gate-webp\` and `gate-bc7\` as in 2d (images under 5 MB), and the two
  byte-count lines from 3e
- `cargo test` pass count, and any `SCRIPT ERROR` or `Parse Error` from the
  export (if there is one, push `export.log` and stop there: the hydrant,
  driftwood and BC7 ground script was written without a Godot to check it)
- any `Ground ... BC7 bytes` error lines from the shot or gate logs

Pass for this round: both gates at hole_frames 0 and pops 0, gate-bc7 VRAM
no higher than gate-webp, shots settled. From the manifest I pick the nodes
with the most pool water and blocks, and send a short round 2 of shots aimed
at them. How it looks is Po's call.

## 4. Task 4: outskirts proof and bake timing

Run after section 3 (it reuses 3b's re-pulled cache and 3d's exe). One
baker commit since section 3: every root now logs its own bake time and
placement count, which is what the full-island estimate is made from.
Mount Kalaga and Key Lento are the two outskirts spots from the 2026-12-10
check shots; Seashell rides along for comparison with section 3. If Po's
outskirts screenshot was somewhere else, add that box to `-Region` as
`west,south,east,north` in game metres.

### 4a. Pull and rebuild the baker (the exe from 3d is still current)

```powershell
git -C $Repo pull
cd "$Repo\tools\airport-map"; cargo test --release; cargo build --release; cd $Repo
```

### 4b. Before-shots: 3d's exe on section 3's patch (no detail at Kalaga or Key Lento)

```powershell
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\task3\patch\build\TURF.exe" -Out "$Scratch\task4\shots-before" -Probe "$Repo\evidence\2026-12-11-outskirts\outskirts_probe.gd"
```

### 4c. Patch bake with phase timing: Kalaga, Key Lento and Seashell

```powershell
$env:TURF_BAKE_PROFILE = '1'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$Scratch\task4\patch" -Region '-3700,6450,-3000,7100','-2450,-6050,-1750,-5350','1700,300,2100,620' -TimeoutMin 150
Remove-Item Env:TURF_BAKE_PROFILE
```

### 4d. After-shots: same exe on the task 4 patch

```powershell
Copy-Item "$Scratch\exe\build" "$Scratch\task4\patch\" -Recurse -Force
Copy-Item "$Repo\map3d\island\foliage.bin" "$Scratch\task4\patch\map3d\island\" -Force
& "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$Scratch\task4\patch\build\TURF.exe" -Out "$Scratch\task4\shots-after" -Probe "$Repo\evidence\2026-12-11-outskirts\outskirts_probe.gd"
```

**Push back** to `evidence/2026-12-11-outskirts/`:
- `cargo test` pass count
- from 4c: `bake.log` and `bake.log.err` whole (the `island root ...` lines
  and the `PROFILE:` lines are the timing data), and `map3d\island\manifest.json`
  and `reconciliation.json` (json only, no mesh or ground data)
- `shots-before\` and `shots-after\` (PNGs + logs)
- the PC's CPU model and core count, and free disk space on the scratch drive

From the per-root times I fit time against placements, apply it to every
root's placement count in the manifest, and divide by the bake's thread
count. If the estimate is over 3 hours, I report it with the knobs (ground
px/m, coarse budgets) and nothing else runs. Either way the full bake waits
for Po's go.

## 5. Retopo round (2026-12-11): replaces 3c to 4d

Po stopped the earlier run and switched to testing decimation first. The
whole round, written to be pasted to peepop as is, is in
`evidence/2026-12-11-retopo/PEEPOP-PROMPT.md`: the decimation comparison on
about 70 tiles across the island (pushed on its own), the rest of the 3b re-pull, three bakes of the downtown
block (grid snap, decimation 0.5 and 1) with timing, shots and two gates.
Sections 3c to 4d are not run; their checks are folded into that round or
into the full-bake round that follows Po's go.
