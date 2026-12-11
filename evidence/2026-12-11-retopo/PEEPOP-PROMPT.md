# Prompt for peepop: retopo test round on one downtown root (2026-12-11)

Paste this whole file to peepop. It assumes peepop has seen nothing else.

---

## What this round is and why

TURF bakes a 3D map of the game island once, on each user's own PC, from
their own game install. Po wants that first-run bake to be quick and the
output to be small, without losing any shape detail.

Today the baker shrinks building meshes with **grid snap**: it snaps every
corner to a grid (the "weld", 0.28 to 0.84 m) and merges what lands
together. That crushes flat walls badly (thousands of triangles where a few
would do) and still moves real edges by up to half a grid cell.

The branch now has **decimation** as an option: it removes triangles one
edge at a time from the original game mesh, and only where the surface
stays within a set distance (the "limit") of the original. Glass stays
exact, and thin parts like poles and cables can only shrink along their
length, so they keep their cross-section. It is off by default and turned
on with the environment variable `TURF_DECIMATE`. Its value is the limit as
a share of the grid cell, so `0.5` means "never move the surface more than
half a grid cell", and `1` means "never more than one grid cell". `0` or
unset is today's grid snap, byte for byte.

This round measures, on one small downtown spot, how decimation compares
with grid snap on triangle count, shape drift, bake time and disk size, and
takes screenshots and a performance check of each so Po can look. **It is
not the full island bake. Do not run a full bake in this round.** Every
bake below covers one 1 km block (region `-700,-950,0,-100`: the
construction tower, the glass tower, the marina and the downtown park).

Also in this round: the game-file re-pull that Po stopped earlier gets
finished, because every later bake reads those files.

## How long it takes

About 1 hour of PC time, plus Part B. Part B is a one-time catch-up of
the game-file re-pull Po stopped earlier: about 6 minutes if that run was
nearly done, up to about 70 minutes if it had barely started. The full
bake needs it either way. Part A's results are pushed after about 20
minutes, before Part B starts.

## Rules for this round (no exceptions)

- Run the steps in order. Do not skip, reorder, add steps or change any
  command or number. If something does not match "what correct looks
  like", follow that step's stop rule: push what you have and stop.
- Every bake, export and exe run already has a hard timeout in its script.
  Never start a second copy of a step while one is running.
- Stop only processes you started in this round, by their process id.
- Never edit, move or delete anything in the repo's `map3d\island` folder.
  Copying a file out of it is fine.
- Never commit game files, bake output (`.t3`, `.gbc7`, `.height`,
  `.scenery`), the exe, or any image over 5 MB. The repo is public.
- Do not write the Windows user name, or any full `C:\Users\...` path, in
  commit messages or in the results file. Write `$Scratch\...` instead.
- If Po asks you to stop, stop and push what you have.

## Where things are

Open PowerShell (not as admin) and set these first. They are the same two
folders as in the repo's `HANDOFF.md`.

```powershell
$Repo    = "$env:USERPROFILE\Projects\turf-editor"
$Scratch = "$env:USERPROFILE\AIScratch\turf-editor"
$R       = "$Scratch\retopo"            # everything this round writes goes here
New-Item -ItemType Directory -Force $R | Out-Null
```

The game folder and `sixng.exe` path you need in Part B are on the
`Ingest:` line of `HANDOFF.md` in the repo root (the first and second paths
after `--map-ingest`).

---

## Part 0: Check nothing is still running (1 minute)

Po stopped a bake or re-pull earlier today. Make sure nothing from it is
still running.

```powershell
Get-Process turf-airport-map, TURF -ErrorAction SilentlyContinue | Format-Table Id, ProcessName, StartTime
```

- Nothing listed: go on.
- Something listed that you started earlier today and Po told you to stop:
  stop it with `Stop-Process -Id <that id> -Force`, then go on.
- Something listed that you did not start: **stop here** and tell Po what
  is running. Do not stop it.

## Part 1: Pull, test, build (about 5 minutes)

```powershell
git -C $Repo fetch origin
git -C $Repo switch claude/island-map-tasks
git -C $Repo pull
git -C $Repo log --oneline -1
cd "$Repo\tools\airport-map"; cargo test --release; cargo build --release; cd $Repo
```

What correct looks like:
- `git log` shows commit `ee55d13` or a newer one, and
  `Test-Path "$Repo\evidence\2026-12-11-retopo\sizes.ps1"` prints `True`.
- `cargo test` ends with `test result: ok. 52 passed; 0 failed; 4 ignored`.
- `cargo build` ends with `Finished` and no `error`.

Stop rule: if the test count differs or anything fails, push the test
output (Part E, file `test-output.txt`) and stop.

## Part A: Decimation sweep on five tiles (about 5 to 15 minutes)

This bakes the building meshes of five 256 m tiles four ways (grid snap,
then decimation at 0.25, 0.5 and 1) and measures each against the original
game meshes. It writes only a small `sweep.json` and its log, no map data.

The five tiles, all inside the one downtown block:
- `2_39_43`: the construction tower and the glass tower (the heaviest tile)
- `2_37_40`: the marina
- `2_39_40`: downtown shell
- `2_38_41`: the downtown park
- `2_37_41`: the tile whose mesh grew most in the last fix

```powershell
$env:TURF_SWEEP        = '2_39_43,2_37_40,2_39_40,2_38_41,2_37_41'
$env:TURF_SWEEP_RATIOS = '0,0.25,0.5,1'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\sweep" -Region '-700,-950,0,-100' -TimeoutMin 60
Remove-Item Env:TURF_SWEEP, Env:TURF_SWEEP_RATIOS
Select-String -Path "$R\sweep\bake.log" -Pattern '^SWEEP' | ForEach-Object Line
```

What correct looks like:
- The script prints `exit=0` and an `elapsed_s=` line.
- The log has 20 lines that start `SWEEP 2_` and contain `ratio` (five
  tiles times four settings), each followed by up to five `worst` lines,
  and it ends with `SWEEP DONE: 20 rows`.
- A correct line looks like this (numbers will differ):
  `SWEEP 2_39_43 ratio 0.50 limit 0.140 m: weld 0.28 tris 412345 (opaque ... glass ... road ...) over false | 21.3 s mesh (9.8 s first read) | 5123456 bytes | lost max 0.131 mean 0.0123 m, >0.1 40 >0.28 0 >0.56 0 gone 0 of 812345 | added max 0.120`
- `$R\sweep\map3d\island\sweep.json` exists.

Check that the sweep variables are gone before Part B (this must print
nothing):

```powershell
Get-ChildItem Env: | Where-Object Name -like 'TURF_*'
```

Stop rule: if it prints `HARD TIMEOUT`, `exit=` is not 0, or there is no
`SWEEP DONE` line, push Part E's sweep files and stop.

**Push now** (Part E, the "after Part A" list) before going on, so the
results can be read while Part B runs.

## Part B: Finish the game-file re-pull (about 6 minutes if it was nearly done, up to about 75 minutes if not)

The baker reads a cache of game meshes. Every cache file must be rewritten
in the new format (it now records which surfaces are glass). That re-pull
was stopped partway. Running it again skips every file already done and
carries on with the rest. It also re-pulls about 6,000 pool and fountain
files every time it runs, so even a finished cache takes a few minutes.
The log's `ingest: ... to extract` line says how many files were left.

Use the game folder and `sixng.exe` from the `Ingest:` line of `HANDOFF.md`:

```powershell
& "$Repo\evidence\gate\ingest_water.ps1" -Game '<game folder>' -Sixng '<sixng.exe>' -Out "$R\ingest" -TimeoutMin 150
```

What correct looks like: `exit=0`, and the printed lines include one that
starts `MAP-3D INGEST`.

- If it prints `HARD TIMEOUT`: run the exact same line once more (it
  resumes). If it times out a second time, push Part E's ingest files and
  stop.
- If `exit=` is not 0 or there is no `MAP-3D INGEST` line: push Part E's
  ingest files and stop.

## Part C: Three bakes of the same block, with timing (about 15 minutes total)

The same block baked three ways: grid snap (today), decimation 0.5 and
decimation 1. Each bake took 4 to 5 minutes on this PC in the last
rounds (evidence/2026-12-10-bake-speed), so about 15 minutes for all three. Each bake also bakes the rest of the island at low detail
(that is normal for a block bake) and logs how long each step took.

```powershell
$env:TURF_BAKE_PROFILE = '1'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\grid" -Region '-700,-950,0,-100' -TimeoutMin 60
$env:TURF_DECIMATE = '0.5'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\dec050" -Region '-700,-950,0,-100' -TimeoutMin 60
$env:TURF_DECIMATE = '1'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\dec100" -Region '-700,-950,0,-100' -TimeoutMin 60
Remove-Item Env:TURF_DECIMATE, Env:TURF_BAKE_PROFILE
Get-ChildItem Env: | Where-Object Name -like 'TURF_*'
foreach ($k in 'grid','dec050','dec100') { "== $k"; & "$Repo\evidence\2026-12-11-retopo\sizes.ps1" -Dir "$R\$k\map3d\island" }
```

What correct looks like, for each of the three bakes:
- `exit=0`, an `elapsed_s=` line, and the printed summary includes
  `ISLAND BAKE` (and `ISLAND NODES` / `ISLAND GATES`).
- `bake.log` has `PROFILE` lines and one `island root ...` line per root
  (266 roots, one of them `detail`).
- The `Get-ChildItem Env:` line after the bakes prints nothing.
- `sizes.ps1` prints `SIZE level ...` lines and a `SIZE total bytes` line
  for each of the three.

Stop rule: if any bake prints `HARD TIMEOUT`, a non-zero `exit=`, or no
`ISLAND BAKE` line, push Part E's files for the bakes done so far and stop.

## Part D: Export the exe, screenshots and the performance check (about 30 to 40 minutes)

One exe from this branch, copied next to each bake so each one opens its
own map. The screenshot probe takes the same 14 views of this block on all
three (the construction tower, the glass tower, both shells, downtown from
four sides).

```powershell
& "$Repo\evidence\gate\export.ps1" -Out "$Scratch\exe\build\TURF.exe"
foreach ($k in 'grid','dec050','dec100') {
    Copy-Item "$Scratch\exe\build" "$R\$k\" -Recurse -Force
    Copy-Item "$Repo\map3d\island\foliage.bin" "$R\$k\map3d\island\" -Force
}
foreach ($k in 'grid','dec050','dec100') {
    & "$Repo\evidence\2026-12-10-shape-fix\run_shape.ps1" -Exe "$R\$k\build\TURF.exe" -Out "$R\shots-$k"
}
& "$Repo\evidence\gate\run_probe.ps1" -Exe "$R\grid\build\TURF.exe"   -Probe "$Repo\evidence\gate\step1_probe.gd" -Out "$R\gate-grid"   -Extra @('5')
& "$Repo\evidence\gate\run_probe.ps1" -Exe "$R\dec100\build\TURF.exe" -Probe "$Repo\evidence\gate\step1_probe.gd" -Out "$R\gate-dec100" -Extra @('5')
```

What correct looks like:
- The export prints `export exit=0` and no `SCRIPT ERROR`, `Parse Error`
  or `Failed` lines.
- Each screenshot run prints `exit=0`, and its `shape_probe.log` (in
  `$R\shots-<name>\`) ends with `SHAPE DONE`, with every view
  `settled=true`.
- Each gate run prints `exit=0`, and its `stdout.log` contains a line that
  starts `STEP1 DONE hole_frames=`.

Stop rules:
- Export shows `SCRIPT ERROR`, `Parse Error` or `Failed`: push
  `$Scratch\export.log` and `export.log.err` (Part E) and stop.
- A screenshot or gate run prints `HARD TIMEOUT`: carry on with the next
  run, and say which one timed out in `RESULTS.md`. Do not rerun it.

## Part E: What to push back, and where

All of it goes in the repo folder `evidence/2026-12-11-retopo/` on the
`claude/island-map-tasks` branch. Copy logs and json only, never map data
(`.t3`, `.gbc7`, `.height`, `.scenery`), never the exe, never an image over
5 MB.

**After Part A** (push this straight away):
- `sweep/bake.log`, `sweep/bake.log.err` and `sweep/sweep.json`
  (from `$R\sweep\` and `$R\sweep\map3d\island\sweep.json`)
- `test-output.txt`: the last 20 lines of the `cargo test` output from Part 1

**At the end** (or when a stop rule ends the round):
- `ingest/ingest.log` and `ingest/ingest.log.err` from `$R\ingest\`
- for each of `grid`, `dec050`, `dec100`: `<name>/bake.log`,
  `<name>/bake.log.err`, `<name>/manifest.json` and
  `<name>/reconciliation.json` (the two json files are in
  `$R\<name>\map3d\island\`)
- `sizes.txt`: everything the `sizes.ps1` loop printed in Part C
- `shots-grid/`, `shots-dec050/`, `shots-dec100/`: all PNGs and the logs
  (`shape_probe.log`, `stdout.log`, `stderr.log`)
- `gate-grid/`, `gate-dec100/`: every file the gate wrote, except images
  over 5 MB
- `RESULTS.md`, with:
  - the `exit=` and `elapsed_s=` line of every script run, in order
  - any `HARD TIMEOUT` and which step it was
  - the export's `export exit=` line
  - the PC's CPU model and core and thread count
    (`Get-CimInstance Win32_Processor | Select Name, NumberOfCores, NumberOfLogicalProcessors`)
  - the PC's memory (`(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory`)
  - free space on the scratch drive (`Get-PSDrive ($Scratch.Substring(0,1))`)
  - which step stopped the round, if a stop rule did

How to push (from `$Repo`, after copying the files in):

```powershell
git -C $Repo add evidence/2026-12-11-retopo
git -C $Repo status --short
git -C $Repo commit -m "Retopo round: sweep, grid vs decimation block bakes, shots and gate"
git -C $Repo pull --rebase
git -C $Repo push
```

Before `commit`, look at the `status --short` list: it must show only
files under `evidence/2026-12-11-retopo/`, and no `.t3`, `.gbc7`,
`.height`, `.scenery`, `.exe` or `.pck` file. If it shows anything else,
unstage it (`git -C $Repo restore --staged <path>`) before committing.

## What happens next (not for this round)

From the sweep and the three bakes, Duet picks the decimation setting that
keeps every tile's worst drift no worse than grid snap with no lost thin
parts, works out the full-island bake time and disk size for it, and puts
that to Po. The full bake runs only after Po says go, in a later round.

## Checklist

- [ ] Part 0: nothing left running (or only your own, stopped)
- [ ] Part 1: on `ee55d13` or newer, 52 tests passed, build finished
- [ ] Part A: 20 `SWEEP` lines and `SWEEP DONE`; sweep variables removed
- [ ] Pushed: sweep log, `sweep.json`, `test-output.txt`
- [ ] Part B: re-pull ended with a `MAP-3D INGEST` line
- [ ] Part C: three bakes `exit=0` with `ISLAND BAKE`; `TURF_*` variables removed; sizes printed
- [ ] Part D: export clean; three screenshot runs `SHAPE DONE`; two gate runs `STEP1 DONE`
- [ ] Pushed: ingest logs, three bake logs and json pairs, `sizes.txt`, three shot folders, two gate folders, `RESULTS.md`
- [ ] Nothing pushed outside `evidence/2026-12-11-retopo/`, no map data, no exe, no image over 5 MB
- [ ] Told Po the round is pushed (or which step stopped it)
