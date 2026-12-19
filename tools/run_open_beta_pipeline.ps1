param(
    [string]$OpenBetaDir = "",
    [string]$OpenBetaDataDir = "",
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
$overridesTwFile = Join-Path $patchDir "overrides\overrides_zh_tw.jsonl"
$hiddenBackfillFile = Join-Path $patchDir "overrides\hidden_items_backfill.jsonl"
$hiddenTranslatedFile = Join-Path $patchDir "overrides\hidden_items_translated.jsonl"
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
                ($_.Name -like "NoRestForTheWicked*" -or $_.Name -like "No Rest for the Wicked*") -and $_.Name -ne "NoRestForTheWicked"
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

$officialSnapshot = Join-Path $workDir "official_cn_snapshot.jsonl"
$officialAuditReport = Join-Path $outputDir "official_cn_audit_report.json"
$officialDiffTsv = Join-Path $workDir "official_diff_from_old_beta.tsv"
if (Test-Path $officialSnapshot) {
    Write-Host "=== Step 2b: Auditing official basic CN pack (官中基础包体检) ==="
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & $validateExe `
        --patch $officialSnapshot `
        --glossary (Join-Path $kbDir "glossary\glossary.json") `
        --out-report $officialAuditReport
    $auditExit = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($auditExit -ne 0 -and $auditExit -ne 2) {
        throw "ValidatePatch.exe (official audit) failed unexpectedly ($auditExit)"
    }
    if (Test-Path $officialAuditReport) {
        $auditObj = Get-Content $officialAuditReport -Raw -Encoding UTF8 | ConvertFrom-Json
        Write-Host ("Official CN audit: structural_errors={0}, glossary_errors={1}, warnings={2}, legacy_errors={3}" -f `
            $auditObj.new_structural_error_count, $auditObj.new_glossary_error_count, $auditObj.new_warning_count, $auditObj.legacy_baseline_error_count)
    }
} elseif (Test-Path $officialAuditReport) {
    Remove-Item -Force $officialAuditReport
}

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

$backfillScript = Join-Path $PSScriptRoot "backfill_hidden_items.ps1"
$effectiveOpenBetaDataDir = if (-not [string]::IsNullOrWhiteSpace($OpenBetaDataDir)) { $OpenBetaDataDir } else { $env:NRFW_OPEN_BETA_DATA_DIR }
if ((Test-Path $backfillScript) -and (-not [string]::IsNullOrWhiteSpace($effectiveOpenBetaDataDir)) -and (Test-Path $effectiveOpenBetaDataDir)) {
    Write-Host "=== Step 3c: Generating hidden Open Beta item name/description backfill ==="
    & $backfillScript `
        -OpenBetaDataDir $effectiveOpenBetaDataDir `
        -TargetRawPath (Join-Path $extractedDir "localized_messages_raw.jsonl") `
        -OldBetaPath (Join-Path $oldBetaDir "localized_messages.jsonl") `
        -OutJsonl $hiddenBackfillFile `
        -OutReport (Join-Path $workDir "hidden_items_backfill_report.json") `
        -IncludeExtendedCorrespondence
    if ($LASTEXITCODE -ne 0) { throw "backfill_hidden_items.ps1 failed ($LASTEXITCODE)" }
}

Write-Host "=== Step 4: Building Day-0 runtime patch (schema v2/v3 with strict ID safety) ==="
$autoFile = Join-Path $workDir "auto_matched.jsonl"
$mergedJsonl = Join-Path $outputDir "merged_patch.jsonl"
$mergedTwJsonl = Join-Path $outputDir "merged_patch_zh_tw.jsonl"
$runtimeJson = Join-Path $outputDir "runtime_patch.json"
$pendingRuntime = Join-Path $outputDir "runtime_patch.pending.json"
$staleJson = Join-Path $outputDir "stale_rejected.json"
$oldTextAssets = Join-Path $oldBetaDir "localized_text_assets.json"
$tgtTextAssets = Join-Path $extractedDir "localized_text_assets.json"

$mergeArgs = @(
    "--auto", $autoFile,
    "--target-raw", (Join-Path $extractedDir "localized_messages_raw.jsonl"),
    "--tm-en", (Join-Path $kbDir "tm\tm_by_en_exact.json"),
    "--to-translate", (Join-Path $workDir "to_translate.jsonl"),
    "--out-jsonl", $mergedJsonl,
    "--out-runtime", $pendingRuntime,
    "--out-stale", $staleJson
)
if (Test-Path $overridesFile) { $mergeArgs += @("--overrides", $overridesFile) }
if (Test-Path $overridesTwFile) { $mergeArgs += @("--overrides-tw", $overridesTwFile, "--out-jsonl-tw", $mergedTwJsonl) }
if (Test-Path $hiddenBackfillFile) { $mergeArgs += @("--hidden-backfill", $hiddenBackfillFile) }
if (Test-Path $hiddenTranslatedFile) { $mergeArgs += @("--hidden-backfill", $hiddenTranslatedFile) }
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

$qaTwReport = Join-Path $outputDir "qa_report_zh_tw.json"
if (Test-Path $overridesTwFile) {
    Write-Host "=== Step 5a: Running blocking QA validation on merged_patch_zh_tw.jsonl ==="
    & $validateExe `
        --patch $mergedTwJsonl `
        --glossary (Join-Path $kbDir "glossary\glossary.json") `
        --locale zh_tw `
        --out-report $qaTwReport
    if ($LASTEXITCODE -ne 0) {
        throw "ValidatePatch (zh_tw) failed with blocking errors (exit code $LASTEXITCODE). Inspect: $qaTwReport"
    }
}

# Only publish the candidate after QA. Failed runs keep the last good deployment file.
if (Test-Path -LiteralPath $runtimeJson) {
    [System.IO.File]::Replace($pendingRuntime, $runtimeJson, (Join-Path $outputDir "runtime_patch.previous.json"))
} else {
    [System.IO.File]::Move($pendingRuntime, $runtimeJson)
}

$deltaRuntime = Join-Path $outputDir "runtime_patch_delta.json"
$pendingDeltaRuntime = Join-Path $outputDir "runtime_patch_delta.pending.json"
$mergedDeltaJsonl = Join-Path $outputDir "merged_patch_delta.jsonl"
$mergedDeltaTwJsonl = Join-Path $outputDir "merged_patch_delta_zh_tw.jsonl"
if (Test-Path $officialSnapshot) {
    Write-Host "=== Step 5b: Building delta-only companion patch (最小覆盖/纠错/精校补丁) ==="
    $deltaArgs = @(
        "--auto", $autoFile,
        "--target-raw", (Join-Path $extractedDir "localized_messages_raw.jsonl"),
        "--tm-en", (Join-Path $kbDir "tm\tm_by_en_exact.json"),
        "--to-translate", (Join-Path $workDir "to_translate.jsonl"),
        "--delta-only",
        "--out-jsonl", $mergedDeltaJsonl,
        "--out-runtime", $pendingDeltaRuntime
    )
    if (Test-Path $overridesFile) { $deltaArgs += @("--overrides", $overridesFile) }
    if (Test-Path $overridesTwFile) { $deltaArgs += @("--overrides-tw", $overridesTwFile, "--out-jsonl-tw", $mergedDeltaTwJsonl) }
    if (Test-Path $hiddenBackfillFile) { $deltaArgs += @("--hidden-backfill", $hiddenBackfillFile) }
    if (Test-Path $hiddenTranslatedFile) { $deltaArgs += @("--hidden-backfill", $hiddenTranslatedFile) }
    if (Test-Path $oldTextAssets) { $deltaArgs += @("--old-text-assets", $oldTextAssets) }
    if (Test-Path $tgtTextAssets) { $deltaArgs += @("--target-text-assets", $tgtTextAssets) }
    & $mergeExe @deltaArgs
    if ($LASTEXITCODE -ne 0) { throw "MergePatch.exe (--delta-only) failed ($LASTEXITCODE)" }

    if (Test-Path -LiteralPath $deltaRuntime) {
        [System.IO.File]::Replace($pendingDeltaRuntime, $deltaRuntime, (Join-Path $outputDir "runtime_patch_delta.previous.json"))
    } else {
        [System.IO.File]::Move($pendingDeltaRuntime, $deltaRuntime)
    }
}

$injectScript = Join-Path $PSScriptRoot "inject_ui_hardcoded.ps1"
if (Test-Path $injectScript) {
    Write-Host "=== Step 5c: Injecting hardcoded UI overrides (SC + TC) ==="
    $injectTargets = @($runtimeJson)
    if (Test-Path $deltaRuntime) { $injectTargets += $deltaRuntime }
    & $injectScript -TargetPatchJsonPaths $injectTargets
}

Write-Host ""
Write-Host "=== Open Beta Pipeline Complete (QA Passed) ==="
Write-Host "Diff summary         : $(Join-Path $workDir 'diff_summary.md')"
if (Test-Path $officialAuditReport) {
    Write-Host "Official CN audit    : $officialAuditReport"
}
if (Test-Path $officialDiffTsv) {
    Write-Host "Official vs Old Beta : $officialDiffTsv"
}
Write-Host "Batches index        : $(Join-Path $batchesDir 'batch_index.md')"
Write-Host "Review notebook (MD) : $notebookMd"
Write-Host "To translate (TSV)   : $(Join-Path $workDir 'to_translate.tsv')"
Write-Host "Day-0 runtime patch  : $runtimeJson"
if (Test-Path $deltaRuntime) {
    Write-Host "Delta companion patch: $deltaRuntime"
}
Write-Host "Stale rejected log   : $staleJson"
Write-Host "QA report            : $qaReport"
if (Test-Path $qaTwReport) {
    Write-Host "QA report (zh_tw)    : $qaTwReport"
}
