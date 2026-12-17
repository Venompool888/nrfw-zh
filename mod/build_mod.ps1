param(
    [string]$GameDir = "D:\SteamLibrary\steamapps\common\NoRestForTheWicked"
)

$ErrorActionPreference = "Stop"
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path $csc)) {
    throw "csc.exe not found at $csc"
}

$net6Root = Join-Path $GameDir "dotnet\shared\Microsoft.NETCore.App"
$verDir = Get-ChildItem $net6Root -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
if ($null -eq $verDir) { throw "No .NET 6 runtime found under $net6Root" }
$net6 = $verDir.FullName

$ml6 = Join-Path $GameDir "MelonLoader\net6"
if (-not (Test-Path $ml6)) {
    throw "MelonLoader\net6 not found under $GameDir"
}

$srcPath = Join-Path $PSScriptRoot "src\NRFWChinesePatch.cs"
$distDir = Join-Path $PSScriptRoot "dist"
New-Item -ItemType Directory -Force -Path $distDir | Out-Null
$outDll = Join-Path $distDir "NRFWChinesePatch.dll"

$refs = @(
    (Join-Path $net6 "System.Private.CoreLib.dll"),
    (Join-Path $net6 "System.Runtime.dll"),
    (Join-Path $net6 "netstandard.dll"),
    (Join-Path $net6 "System.Collections.dll"),
    (Join-Path $net6 "System.Linq.dll"),
    (Join-Path $net6 "System.IO.FileSystem.dll"),
    (Join-Path $net6 "System.Console.dll"),
    (Join-Path $net6 "System.Text.RegularExpressions.dll"),
    (Join-Path $net6 "System.Threading.dll"),
    (Join-Path $ml6 "MelonLoader.dll"),
    (Join-Path $ml6 "0Harmony.dll"),
    (Join-Path $ml6 "Newtonsoft.Json.dll")
)

$refArgs = @($refs | ForEach-Object {
    if (-not (Test-Path $_)) { throw "Missing reference assembly: $_" }
    "/reference:$_"
})

Write-Host "Compiling NRFWChinesePatch.cs against $GameDir..."
& $csc /nologo /noconfig /optimize+ /nostdlib+ /nowarn:1685 /platform:x64 /target:library "/out:$outDll" @refArgs $srcPath
if ($LASTEXITCODE -ne 0) {
    throw "Mod compilation failed with exit code $LASTEXITCODE"
}

Write-Host "Compiled successfully: $outDll"
