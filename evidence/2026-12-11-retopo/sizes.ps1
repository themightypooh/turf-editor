param([Parameter(Mandatory = $true)][string]$Dir)   # a bake's map3d\island folder
# Prints bytes per file kind and level (0_, 1_, 2_) for one bake output.
# Reads only file sizes; changes nothing.
$rows = Get-ChildItem $Dir -File | Where-Object { $_.Name -match '^[012]_' } |
    Group-Object { ($_.Name.Substring(0, 1)) + ' ' + $_.Extension } |
    Sort-Object Name
foreach ($g in $rows) {
    "SIZE level {0,-10} files {1,6} bytes {2,14:N0}" -f $g.Name, $g.Count, (($g.Group | Measure-Object Length -Sum).Sum)
}
$all = (Get-ChildItem $Dir -File -Recurse | Measure-Object Length -Sum).Sum
"SIZE total bytes {0:N0}" -f $all
