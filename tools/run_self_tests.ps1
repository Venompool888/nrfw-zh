$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$bin = Join-Path $PSScriptRoot "bin"
$kb = Join-Path $root "kb"
$oldBeta = Join-Path $kb "old_beta"
$tmDir = Join-Path $kb "tm"
$glossary = Join-Path $kb "glossary\glossary.json"

$testRoot = Join-Path $env:TEMP ("nrfw_selftests_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

try {
    # ============================================================
    # TEST 1: ExtractLocalization --min-count fail-fast
    # ============================================================
    Write-Host "=== TEST 1: ExtractLocalization --min-count fail-fast ==="
    $fakeGame = Join-Path $testRoot "t1_fake_game"
    $t1Out = Join-Path $testRoot "t1_out"
    New-Item -ItemType Directory -Force -Path (Join-Path $fakeGame "NoRestForTheWicked_Data") | Out-Null
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & (Join-Path $bin "ExtractLocalization.exe") --game-dir $fakeGame --out-dir $t1Out --label "t1" --min-count 100 2>&1 | Out-Null
    $t1Code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($t1Code -ne 3) {
        throw "TEST 1 FAILED: Expected exit code 3, got $t1Code"
    }
    Write-Host "PASS: Test 1 (aborted with exit code 3 when extracted < min-count)"

    # ============================================================
    # TEST 2 & 3 & 4: Stale override rejection + Homonym Free protection + TextAsset EN-change guard
    # ============================================================
    Write-Host "`n=== TEST 2/3/4: Stale override, Homonym Free, TextAsset EN guard ==="
    $t2Dir = Join-Path $testRoot "t2_diff_merge"
    New-Item -ItemType Directory -Force -Path $t2Dir | Out-Null

    $prevOv = Join-Path $t2Dir "prev_overrides.jsonl"
    [System.IO.File]::WriteAllLines($prevOv, @(
        '{"id":"items.test.staminaAffix","en":"Gain 10 stamina","zh_cn":"获得10点体力"}',
        '{"id":"items.test.validOverride","en":"Welcome to Open Beta, Cerim!","zh_cn":"欢迎来到 Open Beta，塞利姆！"}'
    ), $utf8NoBom)

    $tgtRaw = Join-Path $t2Dir "target_raw.jsonl"
    [System.IO.File]::WriteAllLines($tgtRaw, @(
        '{"bundle":"test.bundle","serialized_file":"CAB-1","path_id":1,"asset_name":"staminaAffix","id":"items.test.staminaAffix","en":"Gain 30 stamina","zh_cn":"","zh_tw":""}',
        '{"bundle":"test.bundle","serialized_file":"CAB-1","path_id":2,"asset_name":"validOverride","id":"items.test.validOverride","en":"Welcome to Open Beta, Cerim!","zh_cn":"","zh_tw":""}',
        '{"bundle":"test.bundle","serialized_file":"CAB-1","path_id":3,"asset_name":"freeSlot","id":"ui.test.freeSlot","en":"Free","zh_cn":"","zh_tw":""}',
        '{"bundle":"test.bundle","serialized_file":"CAB-1","path_id":4,"asset_name":"twoHanded","id":"items.type.twoHanded","en":"Two-Handed","zh_cn":"","zh_tw":""}'
    ), $utf8NoBom)

    & (Join-Path $bin "DiffAndMatch.exe") `
        --baseline (Join-Path $oldBeta "localized_messages.jsonl") `
        --tm-dir $tmDir `
        --glossary $glossary `
        --prev-overrides $prevOv `
        --target $tgtRaw `
        --out-dir $t2Dir
    if ($LASTEXITCODE -ne 0) { throw "DiffAndMatch failed" }

    $toTrans = Get-Content (Join-Path $t2Dir "to_translate.jsonl") -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
    $staminaItem = $toTrans | Where-Object { $_.id -eq "items.test.staminaAffix" }
    if ($null -eq $staminaItem -or $staminaItem.prev_override_zh_cn -ne "获得10点体力") {
        throw "TEST 2 FAILED: Stamina affix should be in to_translate with prev_override_zh_cn='获得10点体力'"
    }
    $freeItem = $toTrans | Where-Object { $_.id -eq "ui.test.freeSlot" }
    if ($null -eq $freeItem -or $freeItem.flag -ne "needs_disambiguation") {
        throw "TEST 3 FAILED: ui.test.freeSlot should be flagged needs_disambiguation"
    }

    # Test ExportBatches priority sorting
    $t2Batches = Join-Path $t2Dir "batches"
    & (Join-Path $bin "ExportBatches.exe") `
        --to-translate (Join-Path $t2Dir "to_translate.jsonl") `
        --old-beta (Join-Path $oldBeta "localized_messages.jsonl") `
        --out-dir $t2Batches `
        --batch-size 40
    if ($LASTEXITCODE -ne 0) { throw "ExportBatches failed" }
    $b1 = Get-ChildItem $t2Batches -Filter "batch_001_P1_*.json"
    if ($b1.Count -ne 1) { throw "Expected batch_001_P1_* for ui.test.freeSlot first" }

    # Fake target localized_text_assets.json: termsOfService unchanged, privacyPolicy changed
    $oldTextAssets = Get-Content (Join-Path $oldBeta "localized_text_assets.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $tos = $oldTextAssets | Where-Object { $_.asset_name -eq "termsOfService" } | Select-Object -First 1
    $pp = $oldTextAssets | Where-Object { $_.asset_name -eq "privacyPolicy" } | Select-Object -First 1
    $tgtTextAssetsPath = Join-Path $t2Dir "target_text_assets.json"
    $tgtTextAssets = @(
        @{ asset_name = "termsOfService"; en = $tos.en; zh_cn = ""; zh_tw = "" },
        @{ asset_name = "privacyPolicy"; en = ($pp.en + "`nUpdated for Open Beta."); zh_cn = ""; zh_tw = "" }
    )
    [System.IO.File]::WriteAllText($tgtTextAssetsPath, ($tgtTextAssets | ConvertTo-Json -Depth 5), $utf8NoBom)

    $mergedJsonl = Join-Path $t2Dir "merged.jsonl"
    $runtimeJson = Join-Path $t2Dir "runtime.json"
    $staleJson = Join-Path $t2Dir "stale.json"

    & (Join-Path $bin "MergePatch.exe") `
        --auto (Join-Path $t2Dir "auto_matched.jsonl") `
        --overrides $prevOv `
        --target-raw $tgtRaw `
        --tm-en (Join-Path $tmDir "tm_by_en_exact.json") `
        --to-translate (Join-Path $t2Dir "to_translate.jsonl") `
        --old-text-assets (Join-Path $oldBeta "localized_text_assets.json") `
        --target-text-assets $tgtTextAssetsPath `
        --out-jsonl $mergedJsonl `
        --out-runtime $runtimeJson `
        --out-stale $staleJson
    if ($LASTEXITCODE -ne 0) { throw "MergePatch failed" }

    $rt = Get-Content $runtimeJson -Raw -Encoding UTF8 | ConvertFrom-Json
    $stale = Get-Content $staleJson -Raw -Encoding UTF8 | ConvertFrom-Json

    if ($stale.stale_rejected_count -ne 1) { throw "TEST 2 FAILED: Expected stale_rejected_count=1, got $($stale.stale_rejected_count)" }
    if ($null -ne $rt.by_id."items.test.staminaAffix") { throw "TEST 2 FAILED: Stale stamina affix leaked into by_id!" }
    if ($rt.by_id."items.test.validOverride" -ne "欢迎来到 Open Beta，塞利姆！") { throw "TEST 2 FAILED: Valid override missing" }
    if ($null -ne $rt.by_en."Free") { throw "TEST 3 FAILED: Ambiguous 'Free' leaked into by_en!" }
    if (-not ($rt.untranslated_ids -contains "ui.test.freeSlot") -or -not ($rt.untranslated_ids -contains "items.test.staminaAffix")) {
        throw "TEST 3 FAILED: untranslated_ids missing expected unresolved IDs"
    }
    if ($null -eq $rt.text_assets.termsOfService -or $null -ne $rt.text_assets.privacyPolicy) {
        throw "TEST 4 FAILED: LocalizedTextAsset EN-change guard failed (tos=$($null -ne $rt.text_assets.termsOfService), pp=$($null -ne $rt.text_assets.privacyPolicy))"
    }
    Write-Host "PASS: Test 2 (stale override rejected), Test 3 (homonym 'Free' blocked & untranslated_ids populated), Test 4 (TextAsset EN-change guard)"

    # ============================================================
    # TEST 5: ValidatePatch structural traps (all 5 must be caught!)
    # ============================================================
    Write-Host "`n=== TEST 5: ValidatePatch structural traps ==="
    $t5Patch = Join-Path $testRoot "t5_traps.jsonl"
    $t5Report = Join-Path $testRoot "t5_report.json"
    [System.IO.File]::WriteAllLines($t5Patch, @(
        '{"id":"t5.missing_macro1","en":"Press [action_dodge] to dodge.","zh_cn":"按下按键闪避。","source_tier":"translated"}',
        '{"id":"t5.missing_macro2","en":"Press [interact] to open.","zh_cn":"按下来打开。","source_tier":"translated"}',
        '{"id":"t5.dup_ph","en":"Deal {0} damage and heal {0} health.","zh_cn":"造成{0}点伤害并恢复生命。","source_tier":"translated"}',
        '{"id":"t5.bad_nest","en":"<b><i>Bold Italic</i></b>","zh_cn":"<b><i>粗斜体</b></i>","source_tier":"translated"}',
        '{"id":"t5.bad_gender","en":"Hello traveler.","zh_cn":"你好，<%g 你 %>。","source_tier":"translated"}'
    ), $utf8NoBom)

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & (Join-Path $bin "ValidatePatch.exe") --patch $t5Patch --glossary $glossary --out-report $t5Report
    $t5Code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($t5Code -ne 2) {
        throw "TEST 5 FAILED: Expected exit code 2, got $t5Code"
    }
    $rep5 = Get-Content $t5Report -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rep5.new_structural_error_count -lt 5) {
        throw "TEST 5 FAILED: Expected >= 5 new_structural_error_count, got $($rep5.new_structural_error_count)"
    }
    foreach ($tid in @("t5.missing_macro1", "t5.missing_macro2", "t5.dup_ph", "t5.bad_nest", "t5.bad_gender")) {
        $hit = $rep5.new_issues | Where-Object { $_.id -eq $tid -and $_.severity -eq "error" }
        if (-not $hit) { throw "TEST 5 FAILED: Trap $tid was NOT caught!" }
    }
    Write-Host "PASS: Test 5 (caught all 5 structural traps, new_structural_error_count=$($rep5.new_structural_error_count))"

    # ============================================================
    # TEST 6: Real 旧公测 11,198-entry legacy separation
    # ============================================================
    Write-Host "`n=== TEST 6: Real 旧公测 11,198-entry legacy separation ==="
    $t6Dir = Join-Path $testRoot "t6_real_oldbeta"
    New-Item -ItemType Directory -Force -Path $t6Dir | Out-Null

    & (Join-Path $bin "DiffAndMatch.exe") `
        --baseline (Join-Path $oldBeta "localized_messages.jsonl") `
        --tm-dir $tmDir `
        --glossary $glossary `
        --target (Join-Path $oldBeta "localized_messages_raw.jsonl") `
        --out-dir $t6Dir
    if ($LASTEXITCODE -ne 0) { throw "DiffAndMatch T6 failed" }

    & (Join-Path $bin "MergePatch.exe") `
        --auto (Join-Path $t6Dir "auto_matched.jsonl") `
        --target-raw (Join-Path $oldBeta "localized_messages_raw.jsonl") `
        --tm-en (Join-Path $tmDir "tm_by_en_exact.json") `
        --to-translate (Join-Path $t6Dir "to_translate.jsonl") `
        --old-text-assets (Join-Path $oldBeta "localized_text_assets.json") `
        --target-text-assets (Join-Path $oldBeta "localized_text_assets.json") `
        --out-jsonl (Join-Path $t6Dir "merged.jsonl") `
        --out-runtime (Join-Path $t6Dir "runtime.json")
    if ($LASTEXITCODE -ne 0) { throw "MergePatch T6 failed" }

    & (Join-Path $bin "ValidatePatch.exe") `
        --patch (Join-Path $t6Dir "merged.jsonl") `
        --glossary $glossary `
        --out-report (Join-Path $t6Dir "qa.json")
    if ($LASTEXITCODE -ne 0) {
        throw "TEST 6 FAILED: Expected exit code 0 when legacy baseline has advisories and new_errors=0, got $LASTEXITCODE"
    }
    $rep6 = Get-Content (Join-Path $t6Dir "qa.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rep6.new_translation_error_count -ne 0 -or $rep6.legacy_baseline_error_count -le 0) {
        throw "TEST 6 FAILED: new_errors=$($rep6.new_translation_error_count), legacy_errors=$($rep6.legacy_baseline_error_count)"
    }
    Write-Host "PASS: Test 6 (checked=$($rep6.checked_entries), new_errors=$($rep6.new_translation_error_count), legacy_errors=$($rep6.legacy_baseline_error_count), exit=0)"

    Write-Host "`nALL 6 REGRESSION TESTS PASSED!"
}
finally {
    if (Test-Path $testRoot) {
        Remove-Item -Recurse -Force $testRoot -ErrorAction SilentlyContinue
    }
}
