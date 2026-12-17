param(
    [string]$TargetGameDir = "D:\SteamLibrary\steamapps\common\NoRestForTheWicked",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

$modDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$bundleDir = Join-Path $modDir "dist\NRFW_OpenBeta_ZH_Standalone"
$dllSrc = Join-Path $bundleDir "version.dll"
$jsonSrc = Join-Path $bundleDir "runtime_patch_delta.json"

if (-not (Test-Path $dllSrc)) { throw "Missing $dllSrc. Run build_proxy.ps1 first." }
if (-not (Test-Path $jsonSrc)) { throw "Missing $jsonSrc. Run build_proxy.ps1 first." }
if (-not (Test-Path (Join-Path $TargetGameDir "NoRestForTheWicked.exe"))) {
    throw "NoRestForTheWicked.exe not found in $TargetGameDir"
}

$running = Get-Process -Name "*Wicked*" -ErrorAction SilentlyContinue
if ($running -and -not $Force) {
    $names = ($running | ForEach-Object { "$($_.ProcessName)($($_.Id))" }) -join ", "
    throw "Game process is currently running: $names. Close the game first or pass -Force."
}

Copy-Item -Force $dllSrc (Join-Path $TargetGameDir "version.dll")
Copy-Item -Force $jsonSrc (Join-Path $TargetGameDir "runtime_patch_delta.json")

Write-Output "Deployed standalone patch to: $TargetGameDir"
Get-Item (Join-Path $TargetGameDir "version.dll"), (Join-Path $TargetGameDir "runtime_patch_delta.json") |
    Select-Object FullName, Length, LastWriteTime | Format-Table -AutoSize
