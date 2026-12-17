param(
    [string]$OpenBetaDir = "",
    [string]$Label = "open_beta",
    [int]$BatchSize = 40,
    [int]$MinCount = 1000
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$binDir = Join-Path $PSScriptRoot "bin"
$kbDir = Join-Path $root "kb"
$oldBetaDir = Join-Path $kbDir "old_beta"
$patchDir = Join-Path $kbDir "patches\open_beta"
$extractedDir = Join-Path $patchDir "extracted"
$workDir = Join-Path $patchDir "work"
$batchesDir = Join-Path $workDir "batches"
$overridesFile = Join-Path $patchDir "overrides\overrides.jsonl"
$outputDir = Join-Path $patchDir "output"

if ([string]::IsNullOrWhiteSpace($OpenBetaDir)) {
    $steamLibs = @(
        "D:\SteamLibrary\steamapps\common",
        "C:\Program Files (x86)\Steam\steamapps\common",
        "D:\Steam\steamapps\common",
        "C:\SteamLibrary\steamapps\common"
    )
    $candidates = @()
    foreach ($lib in $steamLibs) {
        if (Test-Path $lib) {
            Get-ChildItem $lib -Directory -ErrorAction SilentlyContinue | Where-Object {
                $_.Name -like "NoRestForTheWicked*" -and $_.Name -ne "NoRestForTheWicked"
            } | ForEach-Object { $candidates += $_.FullName }
        }
    }
    if ($candidates.Count -eq 1) {
        $OpenBetaDir = $candidates[0]
        Write-Host "Auto-detected Open Beta directory: $OpenBetaDir"
    } elseif ($candidates.Count -gt 1) {
        Write-Error ("Multiple Open Beta candidate directories found. Specify -OpenBetaDir explicitly:`n" + ($candidates -join "`n"))
    } else {
        Write-Error "Open Beta directory not found yet. Once installed from Steam, pass -OpenBetaDir `"<path>`" (never point at 旧公测 D:\SteamLibrary\steamapps\common\NoRestForTheWicked unless intended)."
    }
}

$extractExe = Join-Path $binDir "ExtractLocalization.exe"
$diffExe = Join-Path $binDir "DiffAndMatch.exe"
$batchExe = Join-Path $binDir "ExportBatches.exe"
$mergeExe = Join-Path $binDir "MergePatch.exe"
$validateExe = Join-Path $binDir "ValidatePatch.exe"
$notebookExe = Join-Path $binDir "UpdateNotebook.exe"

if (-not (Test-Path $extractExe) -or -not (Test-Path $diffExe) -or -not (Test-Path $batchExe) -or -not (Test-Path $mergeExe) -or -not (Test-Path $validateExe) -or -not (Test-Path $notebookExe)) {
    Write-Host "Tools missing, running build_tools.ps1..."
    & (Join-Path $PSScriptRoot "build_tools.ps1")
}

Write-Host "=== Step 1: Extracting Open Beta texts from $OpenBetaDir (min-count=$MinCount) ==="
& $extractExe --game-dir $OpenBetaDir --out-dir $extractedDir --label $Label --min-count $MinCount
if ($LASTEXITCODE -ne 0) { throw "ExtractLocalization.exe aborted with exit code $LASTEXITCODE" }

Write-Host "=== Step 2: Diffing & matching Open Beta vs 旧公测 KB ==="
$diffArgs = @(
    "--baseline", (Join-Path $oldBetaDir "localized_messages.jsonl"),
    "--tm-dir", (Join-Path $kbDir "tm"),
    "--glossary", (Join-Path $kbDir "glossary\glossary.json"),
    "--target", (Join-Path $extractedDir "localized_messages_raw.jsonl"),
    "--out-dir", $workDir
)
if (Test-Path $overridesFile) {
    $diffArgs += @("--prev-overrides", $overridesFile)
}
& $diffExe @diffArgs
if ($LASTEXITCODE -ne 0) { throw "DiffAndMatch.exe failed ($LASTEXITCODE)" }

Write-Host "=== Step 3: Exporting staged-priority context-grouped translation batches ==="
& $batchExe `
    --to-translate (Join-Path $workDir "to_translate.jsonl") `
    --old-beta (Join-Path $oldBetaDir "localized_messages.jsonl") `
    --out-dir $batchesDir `
    --batch-size $BatchSize
if ($LASTEXITCODE -ne 0) { throw "ExportBatches.exe failed ($LASTEXITCODE)" }

Write-Host "=== Step 3b: Updating uncertainty review notebook (拿不准小本本) ==="
$notebookJsonl = Join-Path $patchDir "review_notebook.jsonl"
$notebookMd = Join-Path $patchDir "review_notebook.md"
$notebookTsv = Join-Path $patchDir "review_notebook.tsv"
& $notebookExe `
    --notebook $notebookJsonl `
    --to-translate (Join-Path $workDir "to_translate.jsonl") `
    --out-md $notebookMd `
    --out-tsv $notebookTsv
if ($LASTEXITCODE -ne 0) { throw "UpdateNotebook.exe failed ($LASTEXITCODE)" }

Write-Host "=== Step 4: Building Day-0 runtime patch (schema v2 with strict ID safety) ==="
$autoFile = Join-Path $workDir "auto_matched.jsonl"
$mergedJsonl = Join-Path $outputDir "merged_patch.jsonl"
$runtimeJson = Join-Path $outputDir "runtime_patch.json"
$staleJson = Join-Path $outputDir "stale_rejected.json"
$oldTextAssets = Join-Path $oldBetaDir "localized_text_assets.json"
$tgtTextAssets = Join-Path $extractedDir "localized_text_assets.json"

$mergeArgs = @(
    "--auto", $autoFile,
    "--target-raw", (Join-Path $extractedDir "localized_messages_raw.jsonl"),
    "--tm-en", (Join-Path $kbDir "tm\tm_by_en_exact.json"),
    "--to-translate", (Join-Path $workDir "to_translate.jsonl"),
    "--out-jsonl", $mergedJsonl,
    "--out-runtime", $runtimeJson,
    "--out-stale", $staleJson
)
if (Test-Path $overridesFile) { $mergeArgs += @("--overrides", $overridesFile) }
if (Test-Path $oldTextAssets) { $mergeArgs += @("--old-text-assets", $oldTextAssets) }
if (Test-Path $tgtTextAssets) { $mergeArgs += @("--target-text-assets", $tgtTextAssets) }

& $mergeExe @mergeArgs
if ($LASTEXITCODE -ne 0) { throw "MergePatch.exe failed ($LASTEXITCODE)" }

Write-Host "=== Step 5: Running blocking QA validation on merged_patch.jsonl ==="
$qaReport = Join-Path $outputDir "qa_report.json"
& $validateExe `
    --patch $mergedJsonl `
    --glossary (Join-Path $kbDir "glossary\glossary.json") `
    --out-report $qaReport
if ($LASTEXITCODE -ne 0) {
    throw "ValidatePatch failed with blocking errors (exit code $LASTEXITCODE). Inspect: $qaReport"
}

Write-Host ""
Write-Host "=== Open Beta Pipeline Complete (QA Passed) ==="
Write-Host "Diff summary         : $(Join-Path $workDir 'diff_summary.md')"
Write-Host "Batches index        : $(Join-Path $batchesDir 'batch_index.md')"
Write-Host "Review notebook (MD) : $notebookMd"
Write-Host "To translate (TSV)   : $(Join-Path $workDir 'to_translate.tsv')"
Write-Host "Day-0 runtime patch  : $runtimeJson"
Write-Host "Stale rejected log   : $staleJson"
Write-Host "QA report            : $qaReport"
