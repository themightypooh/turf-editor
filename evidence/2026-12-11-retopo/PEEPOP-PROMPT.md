# Prompt for peepop: retopo test round (2026-12-11)

Paste this whole file to peepop. It assumes peepop has seen nothing else.

---

## What this round is and why

TURF bakes a 3D map of the game island once, on each user's own PC, from
their own game install. Po wants that first-run bake to be quick and the
output to be small, without losing any shape detail.

Today the baker shrinks building meshes with **grid snap**: it snaps every
corner to a grid (the "weld", 0.28 to 0.84 m) and merges what lands
together. That keeps thousands of triangles on flat walls where a few would
do, and still moves real edges by up to half a grid cell.

The branch now has **decimation** as an option: it removes triangles one
edge at a time from the original game mesh, and only where the surface
stays within a set distance (the "limit") of the original. Glass stays
exact, and thin parts like poles and cables can only shrink along their
length, so they keep their cross-section. It is off by default and turned
on with the environment variable `TURF_DECIMATE`. Its value is the limit as
a share of the grid cell: `0.5` means "never move the surface more than
half a grid cell", `1` means "never more than one grid cell". `0` or unset
is today's grid snap, byte for byte. It changes building and prop meshes
only; ground, terrain height, trees and water are not touched.

This round has two halves:

1. **The comparison (Part 1, pushed on its own).** Grid snap against
   decimation at three limits, on about 70 tiles of 256 m picked to cover
   every kind of mesh on the map: downtown and glass towers, freeway
   overpasses and road decks, long bridges, the marina, villas with pools,
   plain houses, refinery pipes and steel frames (thin parts), grandstand
   roofs, warehouses, ship hulls, hangars, cliffs and caves, Mount Kalaga,
   Key Lento and Seashell. It measures triangles, the worst and average
   shape drift against the original game meshes, mesh time and size per
   tile. It writes no map data.
2. **One block, three ways (Parts 2 to 4).** Finish the game-file re-pull
   Po stopped earlier, bake one downtown block with grid snap and with two
   decimation settings, then screenshots and a performance check.

**Neither half is the full island bake. Do not run a full bake.**

## How long it takes

| Part | What | Time |
|---|---|---|
| 0 | Check nothing is running | 1 min |
| 1a | Pull, test, build | about 5 min |
| 1b | The comparison, then push | about 15 to 30 min (first run of this size, so an estimate; hard limit 90 min) |
| 2 | Finish the re-pull | about 6 min if the stopped run was nearly done, up to about 70 min if it had barely started (one-time; the full bake needs it too) |
| 3 | Three bakes of one block | about 15 min (each took 4 to 5 min on this PC before) |
| 4 | Exe, screenshots, two performance checks | about 30 to 40 min |
| 5 | Push | 5 min |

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

The game folder and `sixng.exe` path you need in Part 2 are on the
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

## Part 1a: Pull, test, build (about 5 minutes)

```powershell
git -C $Repo fetch origin
git -C $Repo switch claude/island-map-tasks
git -C $Repo pull
git -C $Repo log --oneline -1
Test-Path "$Repo\evidence\2026-12-11-retopo\sizes.ps1"
cd "$Repo\tools\airport-map"
cargo test --release *> "$R\test-output.txt"; Get-Content "$R\test-output.txt" -Tail 5
cargo build --release
cd $Repo
```

What correct looks like:
- `git log` shows commit `8368bd2` or a newer one, and `Test-Path`
  prints `True`.
- The test output ends with `test result: ok. 52 passed; 0 failed; 4 ignored`.
- `cargo build` ends with `Finished` and no `error`.

Stop rule: if the test count differs or anything fails, push
`$R\test-output.txt` (see Part 5 for how) and stop.

## Part 1b: The comparison (about 15 to 30 minutes), then push it

The sweep takes a list of tiles. A level-2 id (`2_x_y`) is one 256 m tile.
A root id (`0_x_y`) is a 1 km block, and stands for its three busiest
256 m tiles; the log shows which tiles each root picked (`SWEEP PICK`).

What each entry covers:

| Entry | Area | Why it's in the sample |
|---|---|---|
| `2_39_43` | construction tower and glass tower | densest tile on the map, most glass |
| `2_37_40` | marina | boats, docks, marina buildings |
| `2_39_40` | downtown shell | big plain towers |
| `2_38_41` | downtown park | mixed street level, props |
| `2_37_41` | downtown | its mesh grew most in the last fix |
| `0_9_9` | north downtown | highrise towers |
| `0_11_9` | Seashell | beach hotel towers and car parks |
| `0_8_10` | west freeway | freeway blocks and overpass road decks |
| `0_10_10` | port | two-layer roads, tunnel, car parks |
| `0_7_10` | airport | car park ramps, hangars, the most road lanes |
| `0_3_5` | west | long span bridges |
| `0_7_14` | south | sea bridges out to the keys |
| `0_11_11` | southeast | villas with pools |
| `0_7_15` | Key Lento | small town: shops, hotel |
| `0_8_15` | Key Lento | plain houses, fire station |
| `0_8_6` | countryside | houses, stables, motel |
| `0_2_5` | refinery | pipes (thin parts) |
| `0_2_4` | refinery | steel frames (thin parts) |
| `0_3_7` | racetrack | grandstand roofs and trusses |
| `0_6_3` | Mount Kalaga | tourist centre, sawmill, smokestack |
| `0_8_3` | north cliffs | cliff meshes and road bridges |
| `0_7_6` | industrial | warehouses and factories (big simple boxes) |
| `0_3_14` | sea | cargo ship hulls (curved) |
| `0_3_16` | airfield | hangars |
| `0_6_8` | coast | observation tower (a third of it is glass) |
| `0_5_7` | caverns | karst caves (rough rock) |

```powershell
$env:TURF_SWEEP = '2_39_43,2_37_40,2_39_40,2_38_41,2_37_41,0_9_9,0_11_9,0_8_10,0_10_10,0_7_10,0_3_5,0_7_14,0_11_11,0_7_15,0_8_15,0_8_6,0_2_5,0_2_4,0_3_7,0_6_3,0_8_3,0_7_6,0_3_14,0_3_16,0_6_8,0_5_7'
$env:TURF_SWEEP_RATIOS   = '0,0.25,0.5,1'
$env:TURF_SWEEP_PER_ROOT = '3'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\sweep" -Region '-700,-950,0,-100' -TimeoutMin 90
Remove-Item Env:TURF_SWEEP, Env:TURF_SWEEP_RATIOS, Env:TURF_SWEEP_PER_ROOT
Get-ChildItem Env: | Where-Object Name -like 'TURF_*'
Select-String -Path "$R\sweep\bake.log" -Pattern '^SWEEP (PICK|DONE|\d+ tiles)' | ForEach-Object Line
```

(The `-Region` here only lets the baker start; the sweep bakes only the
tiles listed above and writes nothing but `sweep.json`.)

What correct looks like:
- The script prints `exit=0` and an `elapsed_s=` line.
- The `Get-ChildItem Env:` line prints nothing.
- The log shows `SWEEP PICK` lines (about three per root), then a line
  `SWEEP <n> tiles, ratios [0.0, 0.25, 0.5, 1.0]` with n around 70.
- Then four lines per tile that start `SWEEP 2_` and contain `ratio`, each
  followed by up to five `worst` lines. A correct line looks like this
  (numbers will differ):
  `SWEEP 2_39_43 ratio 0.50 limit 0.140 m: weld 0.28 tris 412345 (opaque ... glass ... road ...) over false | 21.3 s mesh (9.8 s first read) | 5123456 bytes | lost max 0.131 mean 0.0123 m, >0.1 40 >0.28 0 >0.56 0 gone 0 of 812345 | added max 0.120`
- The last line is `SWEEP DONE: <4 times n> rows`, and
  `$R\sweep\map3d\island\sweep.json` exists.

Stop rule: if it prints `HARD TIMEOUT`, `exit=` is not 0, or there is no
`SWEEP DONE` line, push what is listed below and stop.

**Push now, before Part 2.** Copy into `$Repo\evidence\2026-12-11-retopo\`:
- `sweep\bake.log` and `sweep\bake.log.err` (from `$R\sweep\`)
- `sweep\sweep.json` (from `$R\sweep\map3d\island\sweep.json`)
- `test-output.txt` (from `$R\`)

Then commit and push as Part 5 shows, with the message
`Retopo comparison: sweep across the island`. Tell Po it's pushed, then go
straight on to Part 2.

## Part 2: Finish the game-file re-pull (about 6 to 70 minutes)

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
  resumes). If it times out a second time, push Part 5's ingest files and
  stop.
- If `exit=` is not 0 or there is no `MAP-3D INGEST` line: push Part 5's
  ingest files and stop.

## Part 3: Three bakes of one downtown block, with timing (about 15 minutes)

The block is region `-700,-950,0,-100` (the construction tower, the glass
tower, the marina and the downtown park), baked three ways: grid snap
(today), decimation 0.5 and decimation 1. Each bake also bakes the rest of
the island at low detail (normal for a block bake) and logs how long each
step took. Each took 4 to 5 minutes on this PC in the last rounds.

```powershell
$env:TURF_BAKE_PROFILE = '1'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\grid" -Region '-700,-950,0,-100' -TimeoutMin 30
$env:TURF_DECIMATE = '0.5'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\dec050" -Region '-700,-950,0,-100' -TimeoutMin 30
$env:TURF_DECIMATE = '1'
& "$Repo\evidence\gate\bake_patch.ps1" -Out "$R\dec100" -Region '-700,-950,0,-100' -TimeoutMin 30
Remove-Item Env:TURF_DECIMATE, Env:TURF_BAKE_PROFILE
Get-ChildItem Env: | Where-Object Name -like 'TURF_*'
& { foreach ($k in 'grid','dec050','dec100') { "== $k"; & "$Repo\evidence\2026-12-11-retopo\sizes.ps1" -Dir "$R\$k\map3d\island" } } | Tee-Object "$R\sizes.txt"
```

What correct looks like, for each of the three bakes:
- `exit=0`, an `elapsed_s=` line, and the printed summary includes
  `ISLAND BAKE` (and `ISLAND NODES` / `ISLAND GATES`).
- `bake.log` has `PROFILE` lines and one `island root ...` line per root
  (266 roots, one of them `detail`).
- The `Get-ChildItem Env:` line after the bakes prints nothing.
- `sizes.txt` has `SIZE level ...` lines and a `SIZE total bytes` line for
  each of the three.

Stop rule: if any bake prints `HARD TIMEOUT`, a non-zero `exit=`, or no
`ISLAND BAKE` line, push Part 5's files for the bakes done so far and stop.

## Part 4: Export the exe, screenshots and the performance check (about 30 to 40 minutes)

One exe from this branch, copied next to each bake so each one opens its
own map. The screenshot probe takes the same 14 views of the block on all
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
  `$Scratch\export.log` and `export.log.err` (Part 5) and stop.
- A screenshot or gate run prints `HARD TIMEOUT`: carry on with the next
  run, and say which one timed out in `RESULTS.md`. Do not rerun it.

## Part 5: What to push back, and how

Everything goes in the repo folder `evidence/2026-12-11-retopo/` on the
`claude/island-map-tasks` branch. Copy logs and json only, never map data
(`.t3`, `.gbc7`, `.height`, `.scenery`), never the exe, never an image over
5 MB.

At the end of the round (or when a stop rule ends it), copy in:
- `ingest/ingest.log` and `ingest/ingest.log.err` from `$R\ingest\`
- for each of `grid`, `dec050`, `dec100`: `<name>/bake.log`,
  `<name>/bake.log.err`, `<name>/manifest.json` and
  `<name>/reconciliation.json` (the two json files are in
  `$R\<name>\map3d\island\`)
- `sizes.txt` from `$R\`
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

How to push (both times):

```powershell
git -C $Repo add evidence/2026-12-11-retopo
git -C $Repo status --short
git -C $Repo commit -m "<message>"
git -C $Repo pull --rebase
git -C $Repo push
```

Use `Retopo comparison: sweep across the island` for the Part 1b push and
`Retopo round: block bakes, shots and gate` for the final one.

Before `commit`, look at the `status --short` list: it must show only
files under `evidence/2026-12-11-retopo/`, and no `.t3`, `.gbc7`,
`.height`, `.scenery`, `.exe` or `.pck` file. If it shows anything else,
unstage it (`git -C $Repo restore --staged <path>`) before committing.

## What happens next (not for this round)

From the comparison and the three bakes, Duet picks the decimation setting
that keeps every tile's worst drift no worse than grid snap, with no lost
thin parts, and falls back to grid snap on any tile that fails. Duet then
works out the full-island bake time and disk size for that setting and
puts it to Po. The full bake runs only after Po says go, in a later round.

## Checklist

- [ ] Part 0: nothing left running (or only your own, stopped)
- [ ] Part 1a: on `8368bd2` or newer, `sizes.ps1` present, 52 tests passed, build finished
- [ ] Part 1b: `SWEEP PICK` lines, about 70 tiles, `SWEEP DONE`; sweep variables removed
- [ ] Pushed the comparison: sweep log, `sweep.json`, `test-output.txt`; told Po
- [ ] Part 2: re-pull ended with a `MAP-3D INGEST` line
- [ ] Part 3: three bakes `exit=0` with `ISLAND BAKE`; `TURF_*` variables removed; `sizes.txt` written
- [ ] Part 4: export clean; three screenshot runs `SHAPE DONE`; two gate runs `STEP1 DONE`
- [ ] Pushed: ingest logs, three bake logs and json pairs, `sizes.txt`, three shot folders, two gate folders, `RESULTS.md`
- [ ] Nothing pushed outside `evidence/2026-12-11-retopo/`, no map data, no exe, no image over 5 MB
- [ ] Told Po the round is pushed (or which step stopped it)
