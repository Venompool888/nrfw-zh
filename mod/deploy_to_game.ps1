param(
    [Parameter(Mandatory=$true)]
    [string]$TargetGameDir,
    [string]$PatchJson = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

if ([string]::IsNullOrWhiteSpace($PatchJson)) {
    $PatchJson = Join-Path $root "kb\patches\open_beta\output\runtime_patch.json"
}

$modDll = Join-Path $PSScriptRoot "dist\NRFWChinesePatch.dll"
$fontsDir = Join-Path $root "kb\old_beta\fonts"

if (-not (Test-Path $TargetGameDir)) { throw "TargetGameDir not found: $TargetGameDir" }
if (-not (Test-Path $modDll)) { throw "Mod DLL not built yet: $modDll (run mod\build_mod.ps1 first)" }
if (-not (Test-Path $PatchJson)) { throw "Patch JSON not found: $PatchJson" }

$modsDest = Join-Path $TargetGameDir "Mods"
$userDataDest = Join-Path $TargetGameDir "UserData\NRFWChinesePatch"
$fontsDest = Join-Path $userDataDest "fonts"

New-Item -ItemType Directory -Force -Path $modsDest, $userDataDest, $fontsDest | Out-Null

Copy-Item -Force $modDll (Join-Path $modsDest "NRFWChinesePatch.dll")
Copy-Item -Force $PatchJson (Join-Path $userDataDest "runtime_patch.json")

Get-ChildItem $fontsDir -Filter "*.otf" -ErrorAction SilentlyContinue | ForEach-Object {
    Copy-Item -Force $_.FullName (Join-Path $fontsDest $_.Name)
}

Write-Host "Deployed Open Beta Chinese patch to $TargetGameDir"
Write-Host "  Mod   : $(Join-Path $modsDest 'NRFWChinesePatch.dll')"
Write-Host "  Patch : $(Join-Path $userDataDest 'runtime_patch.json')"
Write-Host "  Fonts : $fontsDest"
