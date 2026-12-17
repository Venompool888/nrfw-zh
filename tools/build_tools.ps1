$ErrorActionPreference = "Stop"
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path $csc)) {
    throw "csc.exe not found at $csc"
}

$srcDir = Join-Path $PSScriptRoot "src"
$binDir = Join-Path $PSScriptRoot "bin"
New-Item -ItemType Directory -Force -Path $binDir | Out-Null

$assetsDll = Join-Path $binDir "AssetsTools.NET.dll"
$jsonDll = Join-Path $binDir "Newtonsoft.Json.dll"

$targets = @(
    @{ Src = "ExtractLocalization.cs"; Out = "ExtractLocalization.exe"; Refs = @($assetsDll, $jsonDll) },
    @{ Src = "ExtractFonts.cs";        Out = "ExtractFonts.exe";        Refs = @($assetsDll, $jsonDll) },
    @{ Src = "BuildKnowledgeBase.cs";  Out = "BuildKnowledgeBase.exe";  Refs = @($jsonDll) },
    @{ Src = "DiffAndMatch.cs";        Out = "DiffAndMatch.exe";        Refs = @($jsonDll) },
    @{ Src = "ExportBatches.cs";       Out = "ExportBatches.exe";       Refs = @($jsonDll) },
    @{ Src = "MergePatch.cs";          Out = "MergePatch.exe";          Refs = @($jsonDll) },
    @{ Src = "ValidatePatch.cs";       Out = "ValidatePatch.exe";       Refs = @($jsonDll) },
    @{ Src = "UpdateNotebook.cs";      Out = "UpdateNotebook.exe";      Refs = @($jsonDll) }
)

foreach ($t in $targets) {
    $srcPath = Join-Path $srcDir $t.Src
    $outPath = Join-Path $binDir $t.Out
    $refArgs = @($t.Refs | ForEach-Object { "/reference:$_" })
    Write-Host "Compiling $($t.Src) -> $($t.Out)..."
    & $csc /nologo /optimize+ /platform:x64 /target:exe "/out:$outPath" @refArgs $srcPath
    if ($LASTEXITCODE -ne 0) {
        throw "Compilation failed for $($t.Src) with exit code $LASTEXITCODE"
    }
}

Write-Host "All 8 tools built successfully in $binDir"
