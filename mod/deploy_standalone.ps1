param(
    [string]$TargetGameDir = "D:\SteamLibrary\steamapps\common\NoRestForTheWicked",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

function Test-IsStandaloneProxyDll {
    param([string]$DllPath)
    if (-not (Test-Path $DllPath)) {
        return $false
    }
    $bytes = [System.IO.File]::ReadAllBytes($DllPath)
    $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
    if ($ascii.Contains("runtime_patch_delta.json")) {
        return $true
    }
    $unicode = [System.Text.Encoding]::Unicode.GetString($bytes)
    return $unicode.Contains("runtime_patch_delta.json")
}

$modDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$bundleDir = Join-Path $modDir "dist\NRFW_OpenBeta_ZH_Standalone"
$dllSrc = Join-Path $bundleDir "version.dll"
$jsonSrc = Join-Path $bundleDir "runtime_patch_delta.json"

if (-not (Test-Path $dllSrc)) { throw "Missing $dllSrc. Run build_proxy.ps1 first." }
if (-not (Test-Path $jsonSrc)) { throw "Missing $jsonSrc. Run build_proxy.ps1 first." }
if (-not (Test-Path (Join-Path $TargetGameDir "NoRestForTheWicked.exe"))) {
    throw "NoRestForTheWicked.exe not found in $TargetGameDir"
}

$resolvedTarget = [System.IO.Path]::GetFullPath($TargetGameDir).TrimEnd('\', '/')
$running = Get-Process -Name "NoRestForTheWicked" -ErrorAction SilentlyContinue | Where-Object {
    try {
        $procPath = $_.Path
        (-not $procPath) -or ([System.IO.Path]::GetDirectoryName($procPath).TrimEnd('\', '/') -ieq $resolvedTarget)
    } catch {
        $true
    }
}
if ($running -and -not $Force) {
    $names = ($running | ForEach-Object { "$($_.ProcessName)($($_.Id))" }) -join ", "
    throw "Game process is currently running from $resolvedTarget`: $names. Close the game first or pass -Force."
}

$conflicts = @()
$melonDir = Join-Path $TargetGameDir "MelonLoader"
$winmmDll = Join-Path $TargetGameDir "winmm.dll"
if (Test-Path $melonDir) {
    if (Test-Path $winmmDll) {
        Write-Output "MelonLoader 0.7.x (winmm.dll) detected; standalone version.dll supports automatic coexistence."
    } else {
        $conflicts += "MelonLoader directory detected without winmm.dll; older MelonLoader versions use version.dll and would conflict. Upgrade to MelonLoader 0.7.x (winmm.dll) or pass -Force."
    }
}

$melonMod = Join-Path $TargetGameDir "Mods\NRFWChinesePatch.dll"
if (Test-Path $melonMod) {
    $conflicts += "MelonLoader mod detected at '$melonMod' (would double-patch alongside standalone version.dll)."
}

$existingDll = Join-Path $TargetGameDir "version.dll"
if (Test-Path $existingDll) {
    if (Test-IsStandaloneProxyDll -DllPath $existingDll) {
        Write-Output "Existing standalone version.dll detected; upgrading in-place."
    } else {
        $fvi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($existingDll)
        $desc = @($fvi.ProductName, $fvi.FileDescription, $fvi.CompanyName) | Where-Object { $_ } | Select-Object -First 1
        if (-not $desc) { $desc = "unknown / non-standalone" }
        $conflicts += "Non-standalone version.dll already exists at '$existingDll' ($desc)."
    }
}

if ($conflicts.Count -gt 0) {
    $msg = "Coexistence conflict(s) detected:`n - " + ($conflicts -join "`n - ")
    if (-not $Force) {
        throw "$msg`nRemove conflicting MelonLoader/mod files first or pass -Force to overwrite."
    }
    Write-Warning "$msg`nContinuing because -Force was specified."
}

Copy-Item -Force $dllSrc $existingDll
Copy-Item -Force $jsonSrc (Join-Path $TargetGameDir "runtime_patch_delta.json")

Write-Output "Deployed standalone patch to: $TargetGameDir"
Get-Item $existingDll, (Join-Path $TargetGameDir "runtime_patch_delta.json") |
    Select-Object FullName, Length, LastWriteTime | Format-Table -AutoSize
