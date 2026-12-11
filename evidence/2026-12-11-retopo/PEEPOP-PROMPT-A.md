# Prompt for peepop: decimation comparison only (2026-12-11, about 20 minutes)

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

This short round only measures, on five small downtown tiles, how
decimation compares with grid snap on triangle count, shape drift, mesh
time and size. It writes no map data. The bakes, screenshots and the
re-pull come in a later round (PEEPOP-PROMPT.md in the same folder). **It is
not the full island bake. Do not run a full bake in this round.** Every
bake below covers one 1 km block (region `-700,-950,0,-100`: the
construction tower, the glass tower, the marina and the downtown park).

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
output as `test-output.txt` (see Push back) and stop.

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

Check that the sweep variables are gone (this must print nothing):

```powershell
Get-ChildItem Env: | Where-Object Name -like 'TURF_*'
```

Stop rule: if it prints `HARD TIMEOUT`, `exit=` is not 0, or there is no
`SWEEP DONE` line, push the files listed under Push back and stop.

## Push back

Into `evidence/2026-12-11-retopo/` on the `claude/island-map-tasks` branch:
- `sweep/bake.log`, `sweep/bake.log.err` and `sweep/sweep.json`
  (from `$R\sweep\` and `$R\sweep\map3d\island\sweep.json`)
- `test-output.txt`: the last 20 lines of the `cargo test` output from Part 1

```powershell
git -C $Repo add evidence/2026-12-11-retopo
git -C $Repo status --short
git -C $Repo commit -m "Retopo comparison: sweep on five downtown tiles"
git -C $Repo pull --rebase
git -C $Repo push
```

Before `commit`, the `status --short` list must show only files under
`evidence/2026-12-11-retopo/`. Then tell Po it's pushed, and stop: do not
go on to the other prompt until Po says so.

## Checklist

- [ ] Part 0: nothing left running (or only your own, stopped)
- [ ] Part 1: on `ee55d13` or newer, 52 tests passed, build finished
- [ ] Part A: 20 `SWEEP` lines and `SWEEP DONE`; sweep variables removed
- [ ] Pushed: sweep log, `sweep.json`, `test-output.txt`, nothing else
- [ ] Told Po it's pushed (or which step stopped it)


