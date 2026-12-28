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
    $preflight = powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\check_open_beta_compat.ps1" -GameDir $fakeGame
    if ($LASTEXITCODE -ne 2 -or ($preflight -match 'PASSED')) {
        throw "TEST 1 FAILED: Missing assemblies must not pass preflight"
    }
    Write-Host "PASS: Test 1 (incomplete preflight, extraction aborted below min-count)"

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

    # ============================================================
    # TEST 7: UpdateNotebook uncertainty harvesting + location inference + resolved preservation
    # ============================================================
    Write-Host "`n=== TEST 7: UpdateNotebook uncertainty harvesting ==="
    $t7Dir = Join-Path $testRoot "t7_notebook"
    New-Item -ItemType Directory -Force -Path $t7Dir | Out-Null
    $t7Nb = Join-Path $t7Dir "nb.jsonl"
    $t7ToTrans = Join-Path $t7Dir "to_translate.jsonl"
    $t7Ai = Join-Path $t7Dir "ai_out.jsonl"
    $t7Rt = Join-Path $t7Dir "runtime.log"
    $t7Md = Join-Path $t7Dir "nb.md"
    $t7Tsv = Join-Path $t7Dir "nb.tsv"

    [System.IO.File]::WriteAllLines($t7ToTrans, @(
        '{"id":"ui.test.freeSlot","category":"ui.test","asset_name":"freeSlot","tier":"NEW_ID_EXACT_EN","flag":"needs_disambiguation","en":"Free","old_en":"","old_zh_cn":"","candidates":[{"id":"a","en":"Free","zh_cn":"免费","score":1.0}],"matched_glossary":[],"sources":[{"bundle":"static_scenes_all.bundle"}]}',
        '{"id":"needsReview.ui.classScreen.unlockTrait","category":"needsReview.ui","asset_name":"unlockTrait","tier":"BRAND_NEW","flag":"needs_translation","en":"Unlock","old_en":"","old_zh_cn":"","candidates":[],"matched_glossary":[],"sources":[{"bundle":"qdb_assets_all.bundle"}]}'
    ), $utf8NoBom)
    [System.IO.File]::WriteAllLines($t7Ai, @(
        '{"id":"NPCs.quests.aSmallMercy.eleanor.line99","en":"Strike the iron.","zh_cn":"趁热打铁。","uncertain":true,"uncertain_reason":"可能是比喻或铁匠台词"}'
    ), $utf8NoBom)
    [System.IO.File]::WriteAllLines($t7Rt, @(
        '{"ts":"2026-12-18T03:05:00Z","kind":"LocalizedMessage","id":"items.gear.weapons.newSword","asset_name":"newSword","en":"Silent Edge"}'
    ), $utf8NoBom)

    & (Join-Path $bin "UpdateNotebook.exe") `
        --notebook $t7Nb `
        --to-translate $t7ToTrans `
        --ai-output $t7Ai `
        --runtime-log $t7Rt `
        --out-md $t7Md `
        --out-tsv $t7Tsv
    if ($LASTEXITCODE -ne 0) { throw "UpdateNotebook failed" }

    $nbRows = Get-Content $t7Nb -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
    if ($nbRows.Count -ne 4) { throw "TEST 7 FAILED: Expected 4 notebook rows, got $($nbRows.Count)" }
    $traitRow = $nbRows | Where-Object { $_.id -eq "needsReview.ui.classScreen.unlockTrait" }
    if ($traitRow.likely_location -ne "职业选择 / 职业特质界面") {
        throw "TEST 7 FAILED: Unexpected likely_location for unlockTrait: $($traitRow.likely_location)"
    }

    # Mark one resolved and re-run to verify resolved preservation
    $nbModified = $nbRows | ForEach-Object {
        if ($_.id -eq "ui.test.freeSlot") { $_.status = "resolved"; $_.tentative_zh_cn = "空置" }
        $_ | ConvertTo-Json -Compress
    }
    [System.IO.File]::WriteAllLines($t7Nb, $nbModified, $utf8NoBom)
    & (Join-Path $bin "UpdateNotebook.exe") --notebook $t7Nb --to-translate $t7ToTrans --out-md $t7Md --out-tsv $t7Tsv
    $nbAfter = Get-Content $t7Nb -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
    $freeAfter = $nbAfter | Where-Object { $_.id -eq "ui.test.freeSlot" }
    if ($freeAfter.status -ne "resolved" -or $freeAfter.tentative_zh_cn -ne "空置") {
        throw "TEST 7 FAILED: resolved status or manual tentative_zh_cn was overwritten!"
    }
    Write-Host "PASS: Test 7 (harvested 4 uncertain entries across to_translate/ai/runtime, inferred locations, preserved resolved)"

    # TEST 8: A locked label wins over both old ID and exact-English reuse.
    Write-Host "`n=== TEST 8: Locked glossary labels and QA ==="
    $t8 = Join-Path $testRoot "t8_glossary"
    New-Item -ItemType Directory -Path $t8 | Out-Null
    [System.IO.File]::WriteAllLines("$t8\raw.jsonl", @(
        '{"id":"ui.common.insight","en":"Insight"}',
        '{"id":"ui.classScreen.insight","en":"Insight"}',
        '{"id":"ui.classScreen.upper","en":" INSIGHT "}',
        '{"id":"ui.classScreen.gain","en":"Gain {0} Insight"}',
        '{"id":"ui.classScreen.other","en":"Insights into {0}"}',
        '{"id":"items.readableItems.scrolls.scrollF.Name","en":"Cerim''s Scroll of Insight"}'
    ), $utf8NoBom)
    & "$bin\DiffAndMatch.exe" --baseline "$oldBeta\localized_messages.jsonl" --tm-dir $tmDir `
        --glossary $glossary --target "$t8\raw.jsonl" --out-dir $t8
    if ($LASTEXITCODE -ne 0) { throw "DiffAndMatch T8 failed" }
    & "$bin\MergePatch.exe" --auto "$t8\auto_matched.jsonl" --target-raw "$t8\raw.jsonl" `
        --tm-en "$tmDir\tm_by_en_exact.json" --to-translate "$t8\to_translate.jsonl" `
        --out-jsonl "$t8\merged.jsonl" --out-runtime "$t8\runtime.json"
    if ($LASTEXITCODE -ne 0) { throw "MergePatch T8 failed" }
    $rt8 = Get-Content "$t8\runtime.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($id in @('ui.common.insight', 'ui.classScreen.insight', 'ui.classScreen.upper')) {
        if ($rt8.by_id.$id -ne '洞察') { throw "TEST 8 FAILED: $id -> $($rt8.by_id.$id)" }
    }
    if ($rt8.by_en.Insight -ne '洞察' -or $rt8.by_id.'items.readableItems.scrolls.scrollF.Name' -ne '塞利姆洞察卷轴') {
        throw "TEST 8 FAILED: Incorrect fallback or scroll name"
    }
    $pending8 = Get-Content "$t8\to_translate.jsonl" -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
    $gain = $pending8 | Where-Object { $_.id -eq 'ui.classScreen.gain' }
    $other = $pending8 | Where-Object { $_.id -eq 'ui.classScreen.other' }
    if ($gain.matched_glossary.en -notcontains 'Insight' -or $gain.placeholders -notcontains '{0}' -or
        !$other -or $other.matched_glossary.en -contains 'Insight') { throw "TEST 8 FAILED: Incorrect phrase handling" }
    [System.IO.File]::AppendAllLines("$t8\merged.jsonl", [string[]]@(
        '{"id":"ui.classScreen.gain","en":"Gain {0} Insight","zh_cn":"获得{0}点洞察","source_tier":"translated"}',
        '{"id":"ui.classScreen.other","en":"Insights into {0}","zh_cn":"对{0}的见解","source_tier":"translated"}'
    ), $utf8NoBom)
    & "$bin\ValidatePatch.exe" --patch "$t8\merged.jsonl" --glossary $glossary --out-report "$t8\good.json"
    if ($LASTEXITCODE -ne 0) { throw "TEST 8 FAILED: Correct labels or phrases rejected" }
    [System.IO.File]::WriteAllLines("$t8\bad.jsonl", @(
        '{"id":"ui.common.insight","en":"Insight","zh_cn":"详情","source_tier":"EXACT_ID_AND_EN"}',
        '{"id":"ui.classScreen.insight","en":"Insight","zh_cn":"详情","source_tier":"NEW_ID_EXACT_EN"}',
        '{"id":"ui.test.override","en":"Insight","zh_cn":"洞察详情","source_tier":"override"}',
        '{"id":"ui.test.gain","en":"Gain {0} Insight","zh_cn":"获得{0}点详情","source_tier":"translated"}'
    ), $utf8NoBom)
    & "$bin\ValidatePatch.exe" --patch "$t8\bad.jsonl" --glossary $glossary --out-report "$t8\bad.json"
    if ($LASTEXITCODE -ne 2 -or (Get-Content "$t8\bad.json" -Raw -Encoding UTF8 | ConvertFrom-Json).new_glossary_error_count -ne 4) {
        throw "TEST 8 FAILED: Locked terms must not bypass QA"
    }
    Write-Host "PASS: Test 8 (Insight by_id/by_en, phrase and legacy/override checks)"

    # TEST 9: Batch the real class names and descriptions together, including review UI in P1.
    Write-Host "`n=== TEST 9: Class and UI batching ==="
    & "$bin\ExportBatches.exe" --to-translate "$t6Dir\to_translate.jsonl" --old-beta "$oldBeta\localized_messages.jsonl" `
        --out-dir "$t6Dir\batches" --batch-size 40
    if ($LASTEXITCODE -ne 0) { throw "ExportBatches T9 failed" }
    $batchById = @{}
    foreach ($f in Get-ChildItem "$t6Dir\batches" -Filter 'batch_*.json') {
        $batch = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($batch.items.Count -gt 40) { throw "TEST 9 FAILED: oversized batch" }
        foreach ($item in $batch.items) {
            if ($batchById.ContainsKey($item.id)) { throw "TEST 9 FAILED: duplicate $($item.id)" }
            $batchById[$item.id] = $batch
        }
    }
    $classBatches = @($batchById.Keys | Where-Object { $_ -like 'classes.*' } |
        ForEach-Object { $batchById[$_].batch_id } | Sort-Object -Unique)
    if ($classBatches.Count -ne 2 -or $batchById.Count -ne 562) { throw "TEST 9 FAILED: Expected 2 class batches and 562 total entries" }
    foreach ($id in $batchById.Keys | Where-Object { $_ -like 'classes.*Name' }) {
        $desc = $id -replace 'Name$', 'Description'
        if ($batchById.ContainsKey($desc) -and $batchById[$id].batch_id -ne $batchById[$desc].batch_id) {
            throw "TEST 9 FAILED: split class pair $id"
        }
    }
    foreach ($id in @('classes.archerName','needsReview.ui.classScreen.unlockTrait','needsReview.ui.menuSelector.classes')) {
        if ($batchById[$id].priority -ne 'P1_UI_SYSTEM') { throw "TEST 9 FAILED: $id missing from P1" }
    }
    Write-Host "PASS: Test 9 (class pairs and P1 review UI)"

    # ============================================================
    # TEST 10: Official basic CN audit, proofreading workflow, and delta-only patch
    # ============================================================
    Write-Host "`n=== TEST 10: Official basic CN audit & delta-only patch ==="
    $t10 = Join-Path $testRoot "t10_official_cn"
    New-Item -ItemType Directory -Force -Path $t10 | Out-Null
    $t10Raw = Join-Path $t10 "target_raw.jsonl"
    [System.IO.File]::WriteAllLines($t10Raw, @(
        '{"bundle":"pooled.bundle","serialized_file":"CAB-1","path_id":1,"asset_name":"line1","id":"NPCs.crucibleVendorSeneschal.firstInteractionLine1","en":"There was an oath I took. A pact perhaps. Yes...","zh_cn":"我许下了誓言，也可能是个契约，应当是个契约...","zh_tw":""}',
        '{"bundle":"pooled.bundle","serialized_file":"CAB-1","path_id":2,"asset_name":"line4","id":"NPCs.crucibleVendorSeneschal.firstInteractionLine4","en":"And I will open every door.","zh_cn":"而我将打开每一扇门。","zh_tw":""}',
        '{"bundle":"pooled.bundle","serialized_file":"CAB-1","path_id":3,"asset_name":"line5","id":"NPCs.crucibleVendorSeneschal.firstInteractionLine5","en":"And I will open three doors.","zh_cn":"而我将为<%g 你 | 妳 %>开启每一扇试炼之门。","zh_tw":""}',
        '{"bundle":"qdb.bundle","serialized_file":"CAB-1","path_id":4,"asset_name":"insight","id":"ui.common.insight","en":"Insight","zh_cn":"详情","zh_tw":""}',
        '{"bundle":"qdb.bundle","serialized_file":"CAB-1","path_id":5,"asset_name":"brokenDmg","id":"ui.test.brokenDmg","en":"Deal {0} Cerim damage","zh_cn":"造成赛利姆伤害","zh_tw":""}',
        '{"bundle":"qdb.bundle","serialized_file":"CAB-1","path_id":6,"asset_name":"enCopy","id":"ui.test.enCopy","en":"Unlock Trait","zh_cn":"Unlock Trait","zh_tw":""}',
        '{"bundle":"qdb.bundle","serialized_file":"CAB-1","path_id":7,"asset_name":"emptyGap","id":"ui.test.emptyGap","en":"Brand New Skill","zh_cn":"","zh_tw":""}'
    ), $utf8NoBom)

    & "$bin\DiffAndMatch.exe" --baseline "$oldBeta\localized_messages.jsonl" --tm-dir $tmDir `
        --glossary $glossary --target $t10Raw --out-dir $t10
    if ($LASTEXITCODE -ne 0) { throw "DiffAndMatch T10 failed" }

    $t10ToTrans = Get-Content "$t10\to_translate.jsonl" -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
    $t10ById = @{}
    foreach ($r in $t10ToTrans) { $t10ById[$r.id] = $r }

    if ($t10ById["NPCs.crucibleVendorSeneschal.firstInteractionLine4"].flag -ne "official_changed_from_old_beta") {
        throw "TEST 10 FAILED: line4 should be flagged official_changed_from_old_beta"
    }
    if ($t10ById["NPCs.crucibleVendorSeneschal.firstInteractionLine5"].flag -ne "official_stale_after_en_change") {
        throw "TEST 10 FAILED: line5 should be flagged official_stale_after_en_change"
    }
    if ($t10ById["ui.test.brokenDmg"].flag -notin @("needs_proofread_new", "needs_proofread_fuzzy")) {
        throw "TEST 10 FAILED: brokenDmg should be flagged needs_proofread_new or needs_proofread_fuzzy, got $($t10ById['ui.test.brokenDmg'].flag)"
    }
    if ($t10ById["ui.test.enCopy"].flag -ne "official_untranslated_en") {
        throw "TEST 10 FAILED: enCopy should be flagged official_untranslated_en"
    }
    if ($t10ById["ui.test.emptyGap"].flag -ne "needs_translation") {
        throw "TEST 10 FAILED: emptyGap should be flagged needs_translation"
    }
    if (-not (Test-Path "$t10\official_diff_from_old_beta.tsv")) {
        throw "TEST 10 FAILED: official_diff_from_old_beta.tsv missing"
    }
    $diffTsv = Get-Content "$t10\official_diff_from_old_beta.tsv" -Raw -Encoding UTF8
    if ($diffTsv -notmatch "firstInteractionLine4") {
        throw "TEST 10 FAILED: official_diff_from_old_beta.tsv missing firstInteractionLine4"
    }

    # ExportBatches preserves official_zh_cn
    $t10Batches = Join-Path $t10 "batches"
    & "$bin\ExportBatches.exe" --to-translate "$t10\to_translate.jsonl" --old-beta "$oldBeta\localized_messages.jsonl" `
        --out-dir $t10Batches --batch-size 40
    if ($LASTEXITCODE -ne 0) { throw "ExportBatches T10 failed" }
    $t10BatchItems = @{}
    foreach ($bf in Get-ChildItem $t10Batches -Filter "batch_*.json") {
        $bo = Get-Content $bf.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($bi in $bo.items) { $t10BatchItems[$bi.id] = $bi }
    }
    if ($t10BatchItems["ui.test.brokenDmg"].official_zh_cn -ne "造成赛利姆伤害") {
        throw "TEST 10 FAILED: ExportBatches did not preserve official_zh_cn"
    }

    # UpdateNotebook harvests official_stale_en_changed with official_zh_cn in clues
    $t10Nb = Join-Path $t10 "nb.jsonl"
    & "$bin\UpdateNotebook.exe" --notebook $t10Nb --to-translate "$t10\to_translate.jsonl" `
        --out-md "$t10\nb.md" --out-tsv "$t10\nb.tsv"
    if ($LASTEXITCODE -ne 0) { throw "UpdateNotebook T10 failed" }
    $t10NbRows = Get-Content $t10Nb -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
    $staleNb = $t10NbRows | Where-Object { $_.id -eq "NPCs.crucibleVendorSeneschal.firstInteractionLine5" }
    if ($null -eq $staleNb -or $staleNb.reason -ne "official_stale_en_changed" -or ($staleNb.clues -join "|") -notmatch "官中基础包译文") {
        throw "TEST 10 FAILED: UpdateNotebook did not harvest official_stale_en_changed properly"
    }

    # ValidatePatch audit on official_cn_snapshot.jsonl catches structural + glossary + locked + empty bugs
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & "$bin\ValidatePatch.exe" --patch "$t10\official_cn_snapshot.jsonl" --glossary $glossary --out-report "$t10\official_audit.json"
    $auditCode = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($auditCode -ne 2) { throw "TEST 10 FAILED: Expected ValidatePatch exit code 2 on buggy official snapshot, got $auditCode" }
    $auditRep = Get-Content "$t10\official_audit.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($auditRep.new_structural_error_count -lt 2 -or $auditRep.new_glossary_error_count -lt 2) {
        throw "TEST 10 FAILED: Expected >=2 structural & >=2 glossary errors in official audit, got struct=$($auditRep.new_structural_error_count), gloss=$($auditRep.new_glossary_error_count)"
    }
    $lockedHit = $auditRep.new_issues | Where-Object { $_.id -eq "ui.common.insight" -and $_.rule -eq "locked_label_mismatch" }
    $emptyHit = $auditRep.new_issues | Where-Object { $_.id -eq "ui.test.emptyGap" -and $_.rule -eq "empty_translation" }
    if (-not $lockedHit -or -not $emptyHit) {
        throw "TEST 10 FAILED: Official audit missed locked_label_mismatch or empty_translation"
    }

    # MergePatch --delta-only builds minimal override/gap patch
    & "$bin\MergePatch.exe" --auto "$t10\auto_matched.jsonl" --target-raw $t10Raw `
        --tm-en "$tmDir\tm_by_en_exact.json" --to-translate "$t10\to_translate.jsonl" --delta-only `
        --out-jsonl "$t10\merged_delta.jsonl" --out-runtime "$t10\runtime_delta.json"
    if ($LASTEXITCODE -ne 0) { throw "MergePatch --delta-only T10 failed" }
    $rtDelta = Get-Content "$t10\runtime_delta.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rtDelta.patch_mode -ne "delta_only") { throw "TEST 10 FAILED: Expected patch_mode=delta_only" }
    if (($rtDelta.by_en | Get-Member -MemberType NoteProperty).Count -ne 0) { throw "TEST 10 FAILED: delta-only by_en must be empty" }
    if ($rtDelta.by_id."ui.common.insight" -ne "洞察") { throw "TEST 10 FAILED: delta-only missing locked override ui.common.insight=洞察" }
    if ($null -ne $rtDelta.by_id."NPCs.crucibleVendorSeneschal.firstInteractionLine1") {
        throw "TEST 10 FAILED: delta-only should omit unchanged line1"
    }
    if (-not ($rtDelta.untranslated_ids -contains "ui.test.enCopy") -or -not ($rtDelta.untranslated_ids -contains "ui.test.emptyGap")) {
        throw "TEST 10 FAILED: delta-only untranslated_ids missing enCopy or emptyGap"
    }
    if ($rtDelta.untranslated_ids -contains "ui.test.brokenDmg") {
        throw "TEST 10 FAILED: delta-only untranslated_ids must not include brokenDmg which already has official CN"
    }
    Write-Host "PASS: Test 10 (official CN audit, stale/diff/gap detection, notebook clues, delta-only patch)"

    # ============================================================
    # Locate Zig (if available) for native proxy C/C++ tests
    # ============================================================
    $zigExe = $null
    $zigCmd = Get-Command zig -ErrorAction SilentlyContinue
    if ($zigCmd) {
        $zigExe = $zigCmd.Source
    } else {
        foreach ($pat in @(
            "$env:LOCALAPPDATA\Programs\zig\*\zig.exe",
            "$env:LOCALAPPDATA\Programs\zig\zig.exe",
            "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\zig.zig*\*\zig.exe",
            "$env:LOCALAPPDATA\Microsoft\WindowsApps\zig.exe",
            "$env:ProgramFiles\zig\zig.exe"
        )) {
            $foundZig = Get-Item $pat -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($foundZig) {
                $zigExe = $foundZig.FullName
                break
            }
        }
    }

    # ============================================================
    # TEST 11: Standalone version.dll PE / Export / Import / ISA Verification
    # ============================================================
    Write-Host "`n=== TEST 11: Standalone version.dll PE, Export, Import & ISA check ==="
    $bundleDir = Join-Path $root "mod\dist\NRFW_OpenBeta_ZH_Standalone"
    $proxyDll = Join-Path $bundleDir "version.dll"
    $bundleJson = Join-Path $bundleDir "runtime_patch_delta.json"
    $bundleReadme = Join-Path $bundleDir "使用说明.txt"
    foreach ($req in @($proxyDll, $bundleJson, $bundleReadme)) {
        if (-not (Test-Path $req)) { throw "TEST 11 FAILED: Missing bundle artifact $req" }
    }
    $readmeBytes = [System.IO.File]::ReadAllBytes($bundleReadme)
    if ($readmeBytes.Length -lt 3 -or $readmeBytes[0] -ne 0xEF -or $readmeBytes[1] -ne 0xBB -or $readmeBytes[2] -ne 0xBF) {
        throw "TEST 11 FAILED: 使用说明.txt missing UTF-8 BOM"
    }
    foreach ($stale in @(
        (Join-Path $root "mod\dist\standalone\buffer.lib"),
        (Join-Path $root "mod\native_proxy\build_obj\buffer.lib")
    )) {
        if (Test-Path $stale) { throw "TEST 11 FAILED: Stale $stale still exists" }
    }

    if (-not ("NrfwPeInspector" -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public class NrfwPeInspector {
    public ushort Machine;
    public Dictionary<string, string> Exports = new Dictionary<string, string>(StringComparer.Ordinal);
    public List<string> Imports = new List<string>();
    public uint PdataRva;
    public uint PdataSize;

    private static int RvaToOffset(uint rva, List<Tuple<uint, uint, uint, uint>> sections) {
        foreach (var s in sections) {
            uint vAddr = s.Item1;
            uint vSize = s.Item2;
            uint rawPtr = s.Item3;
            uint rawSize = s.Item4;
            uint span = Math.Max(vSize, rawSize);
            if (rva >= vAddr && rva < vAddr + span) {
                uint off = rawPtr + (rva - vAddr);
                return (int)off;
            }
        }
        return -1;
    }

    private static string ReadAsciiZ(byte[] data, int off) {
        if (off < 0 || off >= data.Length) return "";
        int end = off;
        while (end < data.Length && data[end] != 0) end++;
        return Encoding.ASCII.GetString(data, off, end - off);
    }

    public static NrfwPeInspector Inspect(string path) {
        byte[] data = File.ReadAllBytes(path);
        var res = new NrfwPeInspector();
        int e_lfanew = BitConverter.ToInt32(data, 0x3C);
        if (BitConverter.ToUInt32(data, e_lfanew) != 0x00004550) throw new Exception("Invalid PE signature");
        int coff = e_lfanew + 4;
        res.Machine = BitConverter.ToUInt16(data, coff);
        ushort numSections = BitConverter.ToUInt16(data, coff + 2);
        ushort optSize = BitConverter.ToUInt16(data, coff + 16);
        int opt = coff + 20;
        ushort magic = BitConverter.ToUInt16(data, opt);
        if (magic != 0x020B) throw new Exception("Not PE32+");

        int ddStart = opt + 112;
        uint expRva = BitConverter.ToUInt32(data, ddStart);
        uint expSize = BitConverter.ToUInt32(data, ddStart + 4);
        uint impRva = BitConverter.ToUInt32(data, ddStart + 8);
        res.PdataRva = BitConverter.ToUInt32(data, ddStart + 24);
        res.PdataSize = BitConverter.ToUInt32(data, ddStart + 28);

        int secStart = opt + optSize;
        var sections = new List<Tuple<uint, uint, uint, uint>>();
        for (int i = 0; i < numSections; i++) {
            int s = secStart + i * 40;
            uint vSize = BitConverter.ToUInt32(data, s + 8);
            uint vAddr = BitConverter.ToUInt32(data, s + 12);
            uint rawSize = BitConverter.ToUInt32(data, s + 16);
            uint rawPtr = BitConverter.ToUInt32(data, s + 20);
            sections.Add(Tuple.Create(vAddr, vSize, rawPtr, rawSize));
        }

        if (expRva != 0) {
            int expOff = RvaToOffset(expRva, sections);
            uint numNames = BitConverter.ToUInt32(data, expOff + 24);
            uint eatRva = BitConverter.ToUInt32(data, expOff + 28);
            uint nptRva = BitConverter.ToUInt32(data, expOff + 32);
            uint ordRva = BitConverter.ToUInt32(data, expOff + 36);
            int eatOff = RvaToOffset(eatRva, sections);
            int nptOff = RvaToOffset(nptRva, sections);
            int ordOff = RvaToOffset(ordRva, sections);
            for (int i = 0; i < (int)numNames; i++) {
                uint nameRva = BitConverter.ToUInt32(data, nptOff + i * 4);
                ushort ord = BitConverter.ToUInt16(data, ordOff + i * 2);
                uint fnRva = BitConverter.ToUInt32(data, eatOff + ord * 4);
                string name = ReadAsciiZ(data, RvaToOffset(nameRva, sections));
                string fwd = null;
                if (fnRva >= expRva && fnRva < expRva + expSize) {
                    fwd = ReadAsciiZ(data, RvaToOffset(fnRva, sections));
                }
                res.Exports[name] = fwd;
            }
        }

        if (impRva != 0) {
            int impOff = RvaToOffset(impRva, sections);
            while (true) {
                uint nameRva = BitConverter.ToUInt32(data, impOff + 12);
                if (nameRva == 0) break;
                res.Imports.Add(ReadAsciiZ(data, RvaToOffset(nameRva, sections)));
                impOff += 20;
            }
        }
        return res;
    }
}
"@
    }

    $sysVersionDll = Join-Path $env:SystemRoot "System32\version.dll"
    $proxyPe = [NrfwPeInspector]::Inspect($proxyDll)
    $sysPe = [NrfwPeInspector]::Inspect($sysVersionDll)

    if ($proxyPe.Machine -ne 0x8664) { throw "TEST 11 FAILED: version.dll is not AMD64 PE" }
    $proxyExpNames = ($proxyPe.Exports.Keys | Sort-Object) -join ","
    $sysExpNames = ($sysPe.Exports.Keys | Sort-Object) -join ","
    if ($proxyPe.Exports.Count -ne 17 -or $proxyExpNames -ne $sysExpNames) {
        throw "TEST 11 FAILED: Export mismatch! proxy=($proxyExpNames) sys=($sysExpNames)"
    }
    if ($proxyPe.Exports["VerLanguageNameA"] -ne "KERNEL32.VerLanguageNameA" -or
        $proxyPe.Exports["VerLanguageNameW"] -ne "KERNEL32.VerLanguageNameW") {
        throw "TEST 11 FAILED: VerLanguageNameA/W must forward to KERNEL32"
    }
    if ($proxyPe.Imports -contains "USER32.dll" -or ($proxyPe.Imports | Where-Object { $_ -ieq "USER32.dll" })) {
        throw "TEST 11 FAILED: version.dll statically imports USER32.dll"
    }
    if (-not ($proxyPe.Imports | Where-Object { $_ -ieq "KERNEL32.dll" })) {
        throw "TEST 11 FAILED: version.dll missing KERNEL32.dll import"
    }
    $proxyBytes = [System.IO.File]::ReadAllBytes($proxyDll)
    $proxyAscii = [System.Text.Encoding]::ASCII.GetString($proxyBytes)
    if (-not $proxyAscii.Contains("v0.3.6-standalone")) {
        throw "TEST 11 FAILED: version.dll missing 'v0.3.6-standalone' version string"
    }
    if ($proxyAscii.Contains("Hotkey F8") -or $proxyAscii.Contains("Subclassed UnityWndClass")) {
        throw "TEST 11 FAILED: version.dll still contains removed F8/WndProc subclass strings"
    }

    $isaChecked = $false
    if ($zigExe) {
        $isaSrc = Join-Path $testRoot "t11_isa_check.c"
        $isaExe = Join-Path $testRoot "t11_isa_check.exe"
        $hdeDir = Join-Path $root "mod\native_proxy\third_party\minhook\src\hde"
        $isaCode = @'
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include "hde64.h"

static uint32_t rva_to_off(uint32_t rva, const IMAGE_SECTION_HEADER* secs, WORD nsec) {
    for (WORD i = 0; i < nsec; ++i) {
        uint32_t span = secs[i].Misc.VirtualSize > secs[i].SizeOfRawData
            ? secs[i].Misc.VirtualSize : secs[i].SizeOfRawData;
        if (rva >= secs[i].VirtualAddress && rva < secs[i].VirtualAddress + span) {
            return secs[i].PointerToRawData + (rva - secs[i].VirtualAddress);
        }
    }
    return 0;
}

int main(int argc, char** argv) {
    if (argc < 2) return 2;
    FILE* f = fopen(argv[1], "rb");
    if (!f) return 3;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t* buf = (uint8_t*)malloc((size_t)sz);
    if (!buf || fread(buf, 1, (size_t)sz, f) != (size_t)sz) return 4;
    fclose(f);

    const IMAGE_DOS_HEADER* dos = (const IMAGE_DOS_HEADER*)buf;
    const IMAGE_NT_HEADERS64* nt = (const IMAGE_NT_HEADERS64*)(buf + dos->e_lfanew);
    const IMAGE_SECTION_HEADER* secs = IMAGE_FIRST_SECTION(nt);
    WORD nsec = nt->FileHeader.NumberOfSections;

    const IMAGE_DATA_DIRECTORY* exc = &nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
    uint32_t pdataOff = rva_to_off(exc->VirtualAddress, secs, nsec);
    uint32_t count = exc->Size / sizeof(IMAGE_RUNTIME_FUNCTION_ENTRY);
    const IMAGE_RUNTIME_FUNCTION_ENTRY* rf = (const IMAGE_RUNTIME_FUNCTION_ENTRY*)(buf + pdataOff);

    long totalInsns = 0;
    long violations = 0;
    for (uint32_t i = 0; i < count; ++i) {
        uint32_t off = rva_to_off(rf[i].BeginAddress, secs, nsec);
        uint32_t len = rf[i].EndAddress - rf[i].BeginAddress;
        uint32_t pos = 0;
        while (pos < len && off + pos < (uint32_t)sz) {
            hde64s hs;
            unsigned int ilen = hde64_disasm(buf + off + pos, &hs);
            if (ilen == 0) break;
            ++totalInsns;
            if ((hs.flags & F_ERROR) ||
                hs.opcode == 0xC4 || hs.opcode == 0xC5 || hs.opcode == 0x62 ||
                (hs.opcode == 0x0F && (hs.opcode2 == 0x38 || hs.opcode2 == 0x3A)) ||
                (hs.opcode == 0x0F && hs.p_rep == 0xF3 && (hs.opcode2 == 0xB8 || hs.opcode2 == 0xBD))) {
                fprintf(stderr, "ISA violation at RVA 0x%lX opcode=0x%02X op2=0x%02X rep=0x%02X flags=0x%X\n",
                        (unsigned long)(rf[i].BeginAddress + pos), hs.opcode, hs.opcode2, hs.p_rep, hs.flags);
                ++violations;
            }
            pos += ilen;
        }
    }
    printf("Decoded %ld insns across %u pdata functions, violations=%ld\n", totalInsns, count, violations);
    free(buf);
    return violations == 0 && totalInsns > 1000 ? 0 : 1;
}
'@
        [System.IO.File]::WriteAllText($isaSrc, $isaCode, $utf8NoBom)
        & $zigExe cc -target x86_64-windows-gnu -mcpu=x86_64 -O2 $isaSrc (Join-Path $hdeDir "hde64.c") -I $hdeDir -o $isaExe
        if ($LASTEXITCODE -ne 0) { throw "TEST 11 FAILED: Could not compile ISA scanner" }
        $isaOut = & $isaExe $proxyDll
        if ($LASTEXITCODE -ne 0) { throw "TEST 11 FAILED: ISA baseline check failed: $isaOut" }
        $isaChecked = $true
        Write-Host "    $isaOut"
    }
    Write-Host "PASS: Test 11 (v0.3.6-standalone string, no F8/WndProc subclass strings, 17/17 exports + VerLanguageName forwarders, zero USER32 import, UTF-8 BOM readme, ISA baseline checked=$isaChecked)"

    # ============================================================
    # TEST 12: patch_json.hpp C++20 Edge-Case Unit Tests & Bundle JSON Check
    # ============================================================
    Write-Host "`n=== TEST 12: patch_json.hpp edge cases & bundle JSON validation ==="
    Add-Type -Path (Join-Path $bin "Newtonsoft.Json.dll")
    $rtObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($bundleJson, $utf8NoBom))
    if ([string]$rtObj["patch_version"] -ne "v0.3.6") {
        throw "TEST 12 FAILED: Expected patch_version='v0.3.6' in $bundleJson, got '$($rtObj["patch_version"])'"
    }
    $rtById = ([Newtonsoft.Json.Linq.JObject]$rtObj["by_id"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $rtTa = ([Newtonsoft.Json.Linq.JObject]$rtObj["text_assets"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $rtUi = ([Newtonsoft.Json.Linq.JObject]$rtObj["by_ui_text"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $rtNamed = ([Newtonsoft.Json.Linq.JObject]$rtObj["by_ui_named_text"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    if ($rtById -le 0 -or $rtUi -le 0 -or $rtNamed -le 0 -or $rtTa -le 0) {
        throw "TEST 12 FAILED: Unexpected empty SC section in $bundleJson"
    }
    $rtTwObj = $rtObj["zh_tw"] -as [Newtonsoft.Json.Linq.JObject]
    if ($null -eq $rtTwObj) {
        throw "TEST 12 FAILED: Missing zh_tw section in dual-locale bundle $bundleJson"
    }
    $twById = ([Newtonsoft.Json.Linq.JObject]$rtTwObj["by_id"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $twTa = ([Newtonsoft.Json.Linq.JObject]$rtTwObj["text_assets"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $twUi = ([Newtonsoft.Json.Linq.JObject]$rtTwObj["by_ui_text"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $twNamed = ([Newtonsoft.Json.Linq.JObject]$rtTwObj["by_ui_named_text"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    if ($twById -le 0 -or $twUi -le 0 -or $twNamed -le 0 -or $twTa -le 0) {
        throw "TEST 12 FAILED: Unexpected empty zh_tw section in $bundleJson"
    }

    # A delta omits official translations. Check the text players actually get
    # against the current extraction, including those fallbacks after a hotfix.
    $rawMessages = Join-Path $kb "patches\open_beta\extracted\localized_messages_raw.jsonl"
    if (Test-Path -LiteralPath $rawMessages) {
        $byLocale = @{ zh_cn = $rtObj["by_id"]; zh_tw = $rtTwObj["by_id"] }
        $slotPattern = [regex]'\{\d+[^}]*\}'
        $checkedIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($line in [System.IO.File]::ReadLines($rawMessages, $utf8NoBom)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $msg = [Newtonsoft.Json.Linq.JObject]::Parse($line)
            $id = [string]$msg["id"]
            $en = [string]$msg["en"]
            if (-not $en -or -not $checkedIds.Add($id)) { continue }
            foreach ($locale in $byLocale.Keys) {
                $value = $byLocale[$locale][$id]
                if ($null -eq $value) { $value = $msg[$locale] }
                if ([string]::IsNullOrWhiteSpace([string]$value)) {
                    throw "TEST 12 FAILED: Missing $locale translation for $id (including official fallback)"
                }
                if ($en.Contains('{') -or ([string]$value).Contains('{')) {
                    $expected = ($slotPattern.Matches($en).Value | Sort-Object) -join '|'
                    $actual = ($slotPattern.Matches([string]$value).Value | Sort-Object) -join '|'
                    if ($expected -cne $actual) {
                        throw "TEST 12 FAILED: $locale placeholders for $id expected [$expected], got [$actual]"
                    }
                }
            }
        }
        if (-not $checkedIds.Count) { throw "TEST 12 FAILED: Empty extraction at $rawMessages" }
        Write-Host "    Checked both locales for $($checkedIds.Count) IDs with English source (presence + placeholders)"
    }

    if ($zigExe) {
        $jsonTestCpp = Join-Path $testRoot "t12_patch_json.cpp"
        $jsonTestExe = Join-Path $testRoot "t12_patch_json.exe"
        $nativeInc = Join-Path $root "mod\native_proxy"
        $cppCode = @'
#include <cstdio>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>
#include "patch_json.hpp"

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "CHECK FAILED line %d: %s\n", __LINE__, #cond); return 1; } } while (0)

int main(int argc, char** argv) {
    nrfw::PatchTables tbl;

    // 1. Null / empty input
    CHECK(!nrfw::ParseRuntimePatchJson(nullptr, 0, tbl));
    CHECK(!nrfw::ParseRuntimePatchJson("", 0, tbl));

    // 2. Empty object + whitespace
    const char* emptyObj = " { } \r\n\t ";
    CHECK(nrfw::ParseRuntimePatchJson(emptyObj, std::strlen(emptyObj), tbl));
    CHECK(tbl.patchVersion.empty());

    // 3. Trailing garbage after root '}'
    const char* trail1 = "{} extra";
    CHECK(!nrfw::ParseRuntimePatchJson(trail1, std::strlen(trail1), tbl));
    const char* trail2 = "{\"by_id\":{\"a\":\"b\"}} trailing";
    CHECK(!nrfw::ParseRuntimePatchJson(trail2, std::strlen(trail2), tbl));

    // 4. Deep nesting (>256) rejected without stack overflow
    std::string deepArr = "{\"extra\":";
    for (int i = 0; i < 400; ++i) deepArr.push_back('[');
    deepArr += "1";
    for (int i = 0; i < 400; ++i) deepArr.push_back(']');
    deepArr += "}";
    CHECK(!nrfw::ParseRuntimePatchJson(deepArr.data(), deepArr.size(), tbl));

    std::string deepObj = "{\"extra\":";
    for (int i = 0; i < 400; ++i) deepObj += "{\"k\":";
    deepObj += "1";
    for (int i = 0; i < 400; ++i) deepObj.push_back('}');
    deepObj += "}";
    CHECK(!nrfw::ParseRuntimePatchJson(deepObj.data(), deepObj.size(), tbl));

    // 5. Unescaped control chars & lone surrogates rejected
    const char* ctrl = "{\"by_id\":{\"a\":\"x\ny\"}}";
    CHECK(!nrfw::ParseRuntimePatchJson(ctrl, std::strlen(ctrl), tbl));
    const char* loneHigh = "{\"by_id\":{\"a\":\"\\uD800\"}}";
    CHECK(!nrfw::ParseRuntimePatchJson(loneHigh, std::strlen(loneHigh), tbl));
    const char* loneLow = "{\"by_id\":{\"a\":\"\\uDC00\"}}";
    CHECK(!nrfw::ParseRuntimePatchJson(loneLow, std::strlen(loneLow), tbl));
    const char* badPair = "{\"by_id\":{\"a\":\"\\uD800\\u0041\"}}";
    CHECK(!nrfw::ParseRuntimePatchJson(badPair, std::strlen(badPair), tbl));

    // 6. Valid surrogate pair accepted
    const char* goodPair = "{\"by_id\":{\"emoji\":\"\\uD83D\\uDE00\"}}";
    CHECK(nrfw::ParseRuntimePatchJson(goodPair, std::strlen(goodPair), tbl));
    CHECK(tbl.byId.size() == 1);
    const std::u16string& em = tbl.byId[u"emoji"];
    CHECK(em.size() == 2 && em[0] == 0xD83Du && em[1] == 0xDE00u);

    // 7. Strict UTF-8 validation in Utf8ToUtf16 (replacement char without swallowing ASCII)
    std::string bad1("\xC0\x80" "A", 3); // overlong
    std::u16string u1 = nrfw::detail::Utf8ToUtf16(bad1);
    CHECK(u1 == u"\uFFFD\uFFFDA");

    std::string bad2("\xED\xA0\x80" "A", 4); // UTF-8 surrogate
    std::u16string u2 = nrfw::detail::Utf8ToUtf16(bad2);
    CHECK(u2 == u"\uFFFD\uFFFD\uFFFDA");

    std::string bad3("\xF4\x90\x80\x80" "A", 5); // > 0x10FFFF
    std::u16string u3 = nrfw::detail::Utf8ToUtf16(bad3);
    CHECK(u3 == u"\uFFFD\uFFFD\uFFFD\uFFFDA");

    std::string bad4("\xE2\x82" "A", 3); // truncated sequence + ASCII A
    std::u16string u4 = nrfw::detail::Utf8ToUtf16(bad4);
    CHECK(u4 == u"\uFFFDA");

    // 8. Legacy v2 single-locale JSON (empty zhTw and empty patchVersion)
    const char* v2Json = "{\"schema_version\":2,\"by_id\":{\"k1\":\"sc1\"},\"text_assets\":{\"ta1\":\"t1\"},\"by_ui_text\":{\"u1\":\"ui1\"},\"by_ui_named_text\":{\"n1\":\"nm1\"}}";
    CHECK(nrfw::ParseRuntimePatchJson(v2Json, std::strlen(v2Json), tbl));
    CHECK(tbl.patchVersion.empty());
    CHECK(tbl.byId.size() == 1 && tbl.textAssets.size() == 1 && tbl.byUiText.size() == 1 && tbl.byUiNamedText.size() == 1);
    CHECK(tbl.zhTw.byId.empty() && tbl.zhTw.textAssets.empty() && tbl.zhTw.byUiText.empty() && tbl.zhTw.byUiNamedText.empty());

    // 9. Dual-locale v3 JSON + non-object zh_tw security rejection
    const char* badTwArr = "{\"zh_tw\":[]}";
    CHECK(!nrfw::ParseRuntimePatchJson(badTwArr, std::strlen(badTwArr), tbl));
    const char* badTwStr = "{\"zh_tw\":\"bad\"}";
    CHECK(!nrfw::ParseRuntimePatchJson(badTwStr, std::strlen(badTwStr), tbl));

    const char* v3Json =
        "{\"schema_version\":3,\"by_id\":{\"k1\":\"sc1\"},\"text_assets\":{\"ta1\":\"t1\"},"
        "\"by_ui_text\":{\"u1\":\"ui1\"},\"by_ui_named_text\":{\"n1\":\"nm1\"},"
        "\"zh_tw\":{\"by_id_count\":2,\"by_id\":{\"k1\":\"tc1\",\"k2\":\"tc2\"},"
        "\"text_assets\":{\"ta1\":\"tw_t1\"},\"by_ui_text\":{\"u1\":\"tw_ui1\"},"
        "\"by_ui_named_text\":{\"n1\":\"tw_nm1\"},\"extra_meta\":[1,2,3]}}";
    CHECK(nrfw::ParseRuntimePatchJson(v3Json, std::strlen(v3Json), tbl));
    CHECK(tbl.patchVersion.empty());
    CHECK(tbl.byId.size() == 1 && tbl.textAssets.size() == 1 && tbl.byUiText.size() == 1 && tbl.byUiNamedText.size() == 1);
    CHECK(tbl.zhTw.byId.size() == 2 && tbl.zhTw.textAssets.size() == 1 && tbl.zhTw.byUiText.size() == 1 && tbl.zhTw.byUiNamedText.size() == 1);
    CHECK(tbl.zhTw.byId[u"k1"] == u"tc1" && tbl.zhTw.byId[u"k2"] == u"tc2");

    // 9b. patch_version parsing, reset on legacy JSON, and non-string rejection
    const char* withVerJson = "{\"schema_version\":3,\"patch_version\":\"v0.3.4\",\"by_id\":{\"k1\":\"sc1\"}}";
    CHECK(nrfw::ParseRuntimePatchJson(withVerJson, std::strlen(withVerJson), tbl));
    CHECK(tbl.patchVersion == "v0.3.4");
    CHECK(tbl.byId.size() == 1);

    // Re-parse legacy JSON without patch_version: tbl.patchVersion must clear to empty
    CHECK(nrfw::ParseRuntimePatchJson(v2Json, std::strlen(v2Json), tbl));
    CHECK(tbl.patchVersion.empty());

    // Non-string patch_version must be rejected
    const char* badVerNum = "{\"patch_version\":123,\"by_id\":{\"k1\":\"sc1\"}}";
    CHECK(!nrfw::ParseRuntimePatchJson(badVerNum, std::strlen(badVerNum), tbl));
    const char* badVerArr = "{\"patch_version\":[\"v0.3.4\"]}";
    CHECK(!nrfw::ParseRuntimePatchJson(badVerArr, std::strlen(badVerArr), tbl));
    const char* badVerObj = "{\"patch_version\":{\"v\":\"0.3.4\"}}";
    CHECK(!nrfw::ParseRuntimePatchJson(badVerObj, std::strlen(badVerObj), tbl));

    // 10. Real runtime_patch_delta.json parse
    if (argc >= 2) {
        std::ifstream f(argv[1], std::ios::binary);
        CHECK(f.good());
        std::string bytes((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
        CHECK(nrfw::ParseRuntimePatchJson(bytes.data(), bytes.size(), tbl));
        CHECK(tbl.patchVersion == "v0.3.6");
        printf("Parsed real JSON: patch_version=%s by_id=%zu text_assets=%zu by_ui_text=%zu by_ui_named_text=%zu | zh_tw: by_id=%zu text_assets=%zu by_ui_text=%zu by_ui_named_text=%zu\n",
               tbl.patchVersion.c_str(),
               tbl.byId.size(), tbl.textAssets.size(), tbl.byUiText.size(), tbl.byUiNamedText.size(),
               tbl.zhTw.byId.size(), tbl.zhTw.textAssets.size(), tbl.zhTw.byUiText.size(), tbl.zhTw.byUiNamedText.size());
    }
    return 0;
}
'@
        [System.IO.File]::WriteAllText($jsonTestCpp, $cppCode, $utf8NoBom)
        & $zigExe c++ -target x86_64-windows-gnu -mcpu=x86_64 -std=c++20 -O2 $jsonTestCpp -I $nativeInc -o $jsonTestExe
        if ($LASTEXITCODE -ne 0) { throw "TEST 12 FAILED: Could not compile patch_json.hpp unit test" }
        $t12Out = & $jsonTestExe $bundleJson
        if ($LASTEXITCODE -ne 0) { throw "TEST 12 FAILED: patch_json.hpp unit test failed" }
        Write-Host "    $t12Out"
        if ($t12Out -notmatch "patch_version=v0\.3\.6 by_id=$rtById text_assets=$rtTa by_ui_text=$rtUi by_ui_named_text=$rtNamed \| zh_tw: by_id=$twById text_assets=$twTa by_ui_text=$twUi by_ui_named_text=$twNamed") {
            throw "TEST 12 FAILED: C++ parsed counts/version did not match Newtonsoft.Json (SC=$rtById/$rtTa/$rtUi/$rtNamed, TW=$twById/$twTa/$twUi/$twNamed)"
        }
    }
    Write-Host "PASS: Test 12 (patch_json.hpp v2/v3/security/UTF-8 edge cases & real bundle SC+TW JSON counts verified)"

    # ============================================================
    # TEST 13: deploy_standalone.ps1 Coexistence & Upgrade Safety Gates
    # ============================================================
    Write-Host "`n=== TEST 13: deploy_standalone.ps1 coexistence & safety checks ==="
    $t13Dir = Join-Path $testRoot "t13_deploy_target"
    New-Item -ItemType Directory -Force -Path $t13Dir | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $t13Dir "NoRestForTheWicked.exe"), "stub", $utf8NoBom)
    $deployScript = Join-Path $root "mod\deploy_standalone.ps1"

    # Clean deploy + clean standalone upgrade without -Force
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 13 FAILED: Initial clean deploy failed" }
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 13 FAILED: In-place standalone upgrade without -Force failed" }

    # Non-standalone version.dll blocked without -Force, allowed with -Force
    [System.IO.File]::WriteAllText((Join-Path $t13Dir "version.dll"), "non-standalone-proxy", $utf8NoBom)
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir 2>&1 | Out-Null
    $rcNonStandalone = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($rcNonStandalone -eq 0) { throw "TEST 13 FAILED: Non-standalone version.dll was not blocked" }
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir -Force | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 13 FAILED: Deploy with -Force over non-standalone version.dll failed" }

    # Legacy MelonLoader\ WITHOUT winmm.dll (0.6.x) blocked without -Force, allowed with -Force
    New-Item -ItemType Directory -Force -Path (Join-Path $t13Dir "MelonLoader") | Out-Null
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir 2>&1 | Out-Null
    $rcMelonLegacy = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($rcMelonLegacy -eq 0) { throw "TEST 13 FAILED: Legacy MelonLoader directory (without winmm.dll) was not blocked" }
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir -Force | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 13 FAILED: Deploy with -Force over legacy MelonLoader directory failed" }

    # MelonLoader 0.7.x coexistence: MelonLoader\ WITH winmm.dll PASSES without -Force
    [System.IO.File]::WriteAllText((Join-Path $t13Dir "winmm.dll"), "stub-melon-07x", $utf8NoBom)
    $t13CoexistOut = (powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) { throw "TEST 13 FAILED: MelonLoader 0.7.x (MelonLoader\ + winmm.dll) should pass without -Force, got exit=$LASTEXITCODE ($t13CoexistOut)" }
    if ($t13CoexistOut -notmatch "coexistence") { throw "TEST 13 FAILED: Expected coexistence message when MelonLoader\ + winmm.dll detected" }

    # Mods\NRFWChinesePatch.dll STILL blocked without -Force even in MelonLoader 0.7.x coexistence mode, allowed with -Force
    New-Item -ItemType Directory -Force -Path (Join-Path $t13Dir "Mods") | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $t13Dir "Mods\NRFWChinesePatch.dll"), "stub", $utf8NoBom)
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir 2>&1 | Out-Null
    $rcModCoexist = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($rcModCoexist -eq 0) { throw "TEST 13 FAILED: Mods\NRFWChinesePatch.dll was not blocked under MelonLoader 0.7.x coexistence" }
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir -Force | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 13 FAILED: Deploy with -Force over Mods\NRFWChinesePatch.dll failed" }
    Remove-Item -Recurse -Force (Join-Path $t13Dir "MelonLoader")
    Remove-Item -Force (Join-Path $t13Dir "winmm.dll")
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deployScript -TargetGameDir $t13Dir 2>&1 | Out-Null
    $rcMod = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($rcMod -eq 0) { throw "TEST 13 FAILED: Mods\NRFWChinesePatch.dll (standalone) was not blocked" }
    Write-Host "PASS: Test 13 (coexistence gates: MelonLoader 0.7.x+winmm.dll allowed, legacy MelonLoader 0.6.x / non-standalone version.dll / Mods\NRFWChinesePatch.dll blocked, upgrade OK)"

    # ============================================================
    # TEST 14: Runtime version.dll Proxy Forwarding & Process-Filter Isolation
    # ============================================================
    Write-Host "`n=== TEST 14: Runtime version.dll forwarding & process-filter isolation ==="
    if ($zigExe) {
        $t14Dir = Join-Path $testRoot "t14_runtime_probe"
        New-Item -ItemType Directory -Force -Path $t14Dir | Out-Null
        Copy-Item -Force $proxyDll (Join-Path $t14Dir "version.dll")
        Copy-Item -Force $bundleJson (Join-Path $t14Dir "runtime_patch_delta.json")

        $probeSrc = Join-Path $t14Dir "probe_version.c"
        $probeExe = Join-Path $t14Dir "probe_version.exe"
        $probeCode = @'
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>

typedef DWORD (WINAPI* PFN_GetFileVersionInfoSizeW)(LPCWSTR, LPDWORD);
typedef BOOL (WINAPI* PFN_GetFileVersionInfoW)(LPCWSTR, DWORD, DWORD, LPVOID);
typedef BOOL (WINAPI* PFN_VerQueryValueW)(LPCVOID, LPCWSTR, LPVOID*, PUINT);
typedef DWORD (WINAPI* PFN_VerLanguageNameW)(DWORD, LPWSTR, DWORD);
typedef DWORD (WINAPI* PFN_VerFindFileW)(DWORD, LPWSTR, LPWSTR, LPWSTR, LPWSTR, PUINT, LPWSTR, PUINT);
typedef DWORD (WINAPI* PFN_VerInstallFileW)(DWORD, LPWSTR, LPWSTR, LPWSTR, LPWSTR, LPWSTR, LPWSTR, PUINT);

int main(void) {
    HMODULE mod = LoadLibraryW(L"version.dll");
    if (!mod) { fprintf(stderr, "LoadLibraryW failed: %lu\n", GetLastError()); return 1; }

    WCHAR loadedPath[MAX_PATH] = {0};
    GetModuleFileNameW(mod, loadedPath, MAX_PATH);
    if (wcsstr(loadedPath, L"t14_runtime_probe") == NULL) {
        fprintf(stderr, "Did not load local proxy version.dll!\n");
        return 1;
    }

    const char* names[17] = {
        "GetFileVersionInfoA", "GetFileVersionInfoByHandle", "GetFileVersionInfoExA",
        "GetFileVersionInfoExW", "GetFileVersionInfoSizeA", "GetFileVersionInfoSizeExA",
        "GetFileVersionInfoSizeExW", "GetFileVersionInfoSizeW", "GetFileVersionInfoW",
        "VerFindFileA", "VerFindFileW", "VerInstallFileA", "VerInstallFileW",
        "VerLanguageNameA", "VerLanguageNameW", "VerQueryValueA", "VerQueryValueW"
    };
    for (int i = 0; i < 17; ++i) {
        if (!GetProcAddress(mod, names[i])) {
            fprintf(stderr, "Missing export %s\n", names[i]);
            return 2;
        }
    }

    PFN_GetFileVersionInfoSizeW pSizeW = (PFN_GetFileVersionInfoSizeW)(void*)GetProcAddress(mod, "GetFileVersionInfoSizeW");
    PFN_GetFileVersionInfoW pInfoW = (PFN_GetFileVersionInfoW)(void*)GetProcAddress(mod, "GetFileVersionInfoW");
    PFN_VerQueryValueW pQueryW = (PFN_VerQueryValueW)(void*)GetProcAddress(mod, "VerQueryValueW");
    PFN_VerLanguageNameW pLangW = (PFN_VerLanguageNameW)(void*)GetProcAddress(mod, "VerLanguageNameW");
    PFN_VerFindFileW pFindW = (PFN_VerFindFileW)(void*)GetProcAddress(mod, "VerFindFileW");
    PFN_VerInstallFileW pInstW = (PFN_VerInstallFileW)(void*)GetProcAddress(mod, "VerInstallFileW");

    WCHAR winDir[MAX_PATH];
    GetWindowsDirectoryW(winDir, MAX_PATH);
    WCHAR k32Path[MAX_PATH];
    GetSystemDirectoryW(k32Path, MAX_PATH);
    wcscat(k32Path, L"\\kernel32.dll");

    DWORD handle = 0;
    DWORD sz = pSizeW(k32Path, &handle);
    if (sz == 0) { fprintf(stderr, "GetFileVersionInfoSizeW returned 0\n"); return 3; }

    BYTE* buf = (BYTE*)HeapAlloc(GetProcessHeap(), 0, sz);
    if (!pInfoW(k32Path, 0, sz, buf)) { fprintf(stderr, "GetFileVersionInfoW failed\n"); return 4; }

    VS_FIXEDFILEINFO* ffi = NULL;
    UINT len = 0;
    if (!pQueryW(buf, L"\\", (LPVOID*)&ffi, &len) || !ffi || ffi->dwSignature != 0xFEEF04BDu) {
        fprintf(stderr, "VerQueryValueW failed\n");
        return 5;
    }

    WCHAR langBuf[128] = {0};
    DWORD langLen = pLangW(0x0409, langBuf, 128);
    if (langLen == 0) { fprintf(stderr, "VerLanguageNameW failed\n"); return 6; }

    WCHAR curDir[MAX_PATH] = {0}, destDir[MAX_PATH] = {0};
    UINT curLen = MAX_PATH, destLen = MAX_PATH;
    pFindW(0, L"kernel32.dll", winDir, winDir, curDir, &curLen, destDir, &destLen);

    WCHAR tmpFile[MAX_PATH] = {0};
    UINT tmpLen = MAX_PATH;
    SetLastError(0);
    DWORD instRc = pInstW(0, L"__nrfw_nonexistent_src__.dll", L"__nrfw_nonexistent_dst__.dll",
                          winDir, winDir, winDir, tmpFile, &tmpLen);
    DWORD instErr = GetLastError();
    if (instRc == 0) { fprintf(stderr, "VerInstallFileW unexpectedly returned 0\n"); return 7; }
    if (instRc == 0x8000u && instErr == ERROR_PROC_NOT_FOUND) {
        fprintf(stderr, "VerInstallFileW hit proxy fallback sentinel (did not forward to System32\\version.dll)\n");
        return 8;
    }
    if ((instRc & 0x10000u) == 0) {
        fprintf(stderr, "VerInstallFileW missing VIF_CANNOTREADSRC (0x10000): rc=0x%lX err=%lu\n",
                (unsigned long)instRc, (unsigned long)instErr);
        return 9;
    }

    printf("Proxy OK: kernel32=%u.%u.%u.%u langLen=%lu instRc=0x%lX instErr=%lu\n",
           HIWORD(ffi->dwFileVersionMS), LOWORD(ffi->dwFileVersionMS),
           HIWORD(ffi->dwFileVersionLS), LOWORD(ffi->dwFileVersionLS),
           (unsigned long)langLen, (unsigned long)instRc, (unsigned long)instErr);

    HeapFree(GetProcessHeap(), 0, buf);
    FreeLibrary(mod);
    return 0;
}
'@
        [System.IO.File]::WriteAllText($probeSrc, $probeCode, $utf8NoBom)
        & $zigExe cc -target x86_64-windows-gnu -mcpu=x86_64 -O2 $probeSrc -lkernel32 -o $probeExe
        if ($LASTEXITCODE -ne 0) { throw "TEST 14 FAILED: Could not compile runtime proxy probe" }

        Push-Location $t14Dir
        try {
            $probeOut = & $probeExe
            if ($LASTEXITCODE -ne 0) { throw "TEST 14 FAILED: Runtime proxy probe exited $LASTEXITCODE ($probeOut)" }
            Write-Host "    $probeOut"
        } finally {
            Pop-Location
        }
        if (Test-Path (Join-Path $t14Dir "nrfw_zh_patch.log")) {
            throw "TEST 14 FAILED: nrfw_zh_patch.log was created in non-game process!"
        }
        Write-Host "PASS: Test 14 (live 17-export proxy forwarding & non-game process filter verified)"
    } else {
        Write-Warning "SKIP: Test 14 (zig.exe not found)"
    }

    # ============================================================
    # TEST 15: ValidatePatch Visual Styling Enhancements & Strict Style/Nesting Gates
    # ============================================================
    Write-Host "`n=== TEST 15: ValidatePatch visual styling whitelist & nesting gates ==="
    $t15Good = Join-Path $testRoot "t15_good.jsonl"
    $t15GoodRep = Join-Path $testRoot "t15_good_report.json"
    [System.IO.File]::WriteAllLines($t15Good, @(
        '{"id":"t15.add_pos_neg","en":"Gain 10% damage, lose 5% health.","zh_cn":"伤害提高<style=Positive>10%</style>，生命值降低<style=Negative>5%</style>。","source_tier":"override"}',
        '{"id":"t15.upgrade_simple_dmg","en":"Deal <style=DamageInstance>{0}</style> damage for <style=SimpleNumber>{1}</style> seconds.","zh_cn":"造成<style=TraitDamage>{0}</style>点伤害，持续<style=Positive>{1}</style>秒。","source_tier":"override"}',
        '{"id":"t15.more_visual_tags","en":"Gain <style=Heavy>Brand</style> and <style=Plagued>Blight</style> for 4s.","zh_cn":"获得<style=Heavy>烙印</style>与<style=Plagued>染疫</style>，持续<style=PositiveNumber>4</style>秒（<style=TraitStat>效果</style><style=TraitAction>触发</style><style=TraitTerm>词条</style><style=TraitCondition>条件</style><style=Trait>特性</style><style=Barrier>护盾</style><style=Muted>说明</style><style=Body>正文</style><style=NegativeNumber>-1</style><style=TraitLoss>损失</style><color=#5B9968>绿字</color>）。","source_tier":"override"}',
        '{"id":"t15.fix_quoted_highlight","en":"<style=\"Highlight\">Player</style> is helping.","zh_cn":"<style=Highlight>玩家</style>正在协助。","source_tier":"override"}',
        '{"id":"t15.valid_nested_bp_heading","en":"<style=bp><style=muted>Common</style></style> <style=Heading>Title</style>","zh_cn":"<style=bp><style=Muted>普通</style></style> <style=Heading><style=Muted>标题</style></style>","source_tier":"override"}',
        '{"id":"t15.legacy_mirrors_en","en":"<style=\"Highlight\">Old</style> <style=negative>bad</style>","zh_cn":"<style=\"Highlight\">旧</style> <style=negative>差</style>","source_tier":"EXACT_ID_AND_EN"}'
    ), $utf8NoBom)

    & (Join-Path $bin "ValidatePatch.exe") --patch $t15Good --glossary $glossary --out-report $t15GoodRep
    if ($LASTEXITCODE -ne 0) {
        throw "TEST 15 FAILED: Valid visual enhancements were rejected (exit=$LASTEXITCODE)"
    }
    $rep15Good = Get-Content $t15GoodRep -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rep15Good.new_translation_error_count -ne 0 -or $rep15Good.legacy_baseline_error_count -ne 0) {
        throw "TEST 15 FAILED: Expected 0 errors on valid visual enhancements, got new=$($rep15Good.new_translation_error_count), legacy=$($rep15Good.legacy_baseline_error_count)"
    }

    $t15Bad = Join-Path $testRoot "t15_bad.jsonl"
    $t15BadRep = Join-Path $testRoot "t15_bad_report.json"
    [System.IO.File]::WriteAllLines($t15Bad, @(
        '{"id":"t15.bad_quoted_style","en":"<style=\"Highlight\">Player</style>","zh_cn":"<style=\"Highlight\">玩家</style>","source_tier":"override"}',
        '{"id":"t15.bad_unknown_style","en":"Gain 10% damage.","zh_cn":"伤害提高<style=Bogus>10%</style>。","source_tier":"override"}',
        '{"id":"t15.bad_case_style","en":"Lose 5% health.","zh_cn":"生命值降低<style=negative>5%</style>。","source_tier":"override"}',
        '{"id":"t15.bad_nested_style","en":"Deal <style=TraitFire>10% Fire</style> damage.","zh_cn":"造成<style=TraitFire><style=Positive>10%</style>火焰</style>伤害。","source_tier":"override"}',
        '{"id":"t15.bad_nested_color","en":"Gain 10% damage.","zh_cn":"<color=#F2E6BD>获得<style=Positive>10%</style>伤害</color>。","source_tier":"override"}',
        '{"id":"t15.bad_drop_elemental","en":"Deal <style=TraitFire>10%</style> Fire damage.","zh_cn":"造成<style=Positive>10%</style>火焰伤害。","source_tier":"override"}',
        '{"id":"t15.bad_drop_heavy","en":"Gain <style=Heavy>Brand</style>.","zh_cn":"获得<style=Highlight>烙印</style>。","source_tier":"override"}',
        '{"id":"t15.bad_drop_link","en":"Click <link=\"a\">here</link> <sprite=0>.","zh_cn":"点击此处。","source_tier":"override"}',
        '{"id":"t15.bad_unclosed_visual","en":"Gain 10% damage.","zh_cn":"伤害提高<style=Positive>10%。","source_tier":"override"}'
    ), $utf8NoBom)

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & (Join-Path $bin "ValidatePatch.exe") --patch $t15Bad --glossary $glossary --out-report $t15BadRep
    $t15BadCode = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($t15BadCode -ne 2) {
        throw "TEST 15 FAILED: Expected exit code 2 on invalid styles/nesting/drops, got $t15BadCode"
    }
    $rep15Bad = Get-Content $t15BadRep -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($tid in @(
        "t15.bad_quoted_style", "t15.bad_unknown_style", "t15.bad_case_style",
        "t15.bad_nested_style", "t15.bad_nested_color", "t15.bad_drop_elemental",
        "t15.bad_drop_heavy", "t15.bad_drop_link", "t15.bad_unclosed_visual"
    )) {
        $hit = $rep15Bad.new_issues | Where-Object { $_.id -eq $tid -and $_.severity -eq "error" }
        if (-not $hit) { throw "TEST 15 FAILED: Trap $tid was NOT caught!" }
    }
    Write-Host "PASS: Test 15 (visual enhancements allowed; quoted/unknown/bad-case/nested/dropped/unclosed styles rejected, errors=$($rep15Bad.new_structural_error_count))"

    # ============================================================
    # TEST 16: Dual-Locale (SC + zh_tw) MergePatch, InjectUI & ValidatePatch --locale zh_tw
    # ============================================================
    Write-Host "`n=== TEST 16: Dual-locale MergePatch + inject_ui_hardcoded + ValidatePatch --locale zh_tw ==="
    $t16Dir = Join-Path $testRoot "t16_dual_locale"
    New-Item -ItemType Directory -Force -Path $t16Dir | Out-Null

    $t16Auto = Join-Path $t16Dir "auto.jsonl"
    [System.IO.File]::WriteAllLines($t16Auto, @(
        '{"id":"ui.t16.same_tw","en":"Hello","zh_cn":"你好","tier":"auto_matched"}',
        '{"id":"ui.t16.diff_tw","en":"Crucible","zh_cn":"试炼","tier":"auto_matched"}'
    ), $utf8NoBom)

    $t16TargetRaw = Join-Path $t16Dir "target_raw.jsonl"
    [System.IO.File]::WriteAllLines($t16TargetRaw, @(
        '{"asset_name":"sameTw","id":"ui.t16.same_tw","en":"Hello","zh_cn":"你好","zh_tw":"你好"}',
        '{"asset_name":"diffTw","id":"ui.t16.diff_tw","en":"Crucible","zh_cn":"试炼","zh_tw":"舊考驗"}',
        '{"asset_name":"newTw","id":"ui.t16.new_tw","en":"Unlock Trait","zh_cn":"解锁特质","zh_tw":""}',
        '{"asset_name":"staleTw","id":"ui.t16.stale_tw","en":"Gain 30 stamina","zh_cn":"获得30点体力","zh_tw":"獲得30點體力"}'
    ), $utf8NoBom)

    $t16OvTw = Join-Path $t16Dir "overrides_zh_tw.jsonl"
    [System.IO.File]::WriteAllLines($t16OvTw, @(
        '{"id":"ui.t16.same_tw","en":"Hello","zh_tw":"你好"}',
        '{"id":"ui.t16.diff_tw","en":"Crucible","zh_tw":"考驗"}',
        '{"id":"ui.t16.new_tw","en":"Unlock Trait","zh_tw":"解鎖特質"}',
        '{"id":"ui.t16.stale_tw","en":"Gain 10 stamina","zh_tw":"獲得10點體力"}',
        '{"id":"ui.t16.missing_id","en":"Ghost","zh_tw":"幽靈"}'
    ), $utf8NoBom)

    $oldTextAssets = Get-Content (Join-Path $oldBeta "localized_text_assets.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $tos = $oldTextAssets | Where-Object { $_.asset_name -eq "termsOfService" } | Select-Object -First 1
    $pp = $oldTextAssets | Where-Object { $_.asset_name -eq "privacyPolicy" } | Select-Object -First 1
    $t16TgtTa = Join-Path $t16Dir "target_text_assets.json"
    [System.IO.File]::WriteAllText($t16TgtTa, (@(
        @{ asset_name = "termsOfService"; en = $tos.en; zh_cn = ""; zh_tw = "" },
        @{ asset_name = "privacyPolicy"; en = ($pp.en + "`nChanged."); zh_cn = ""; zh_tw = "" }
    ) | ConvertTo-Json -Depth 5), $utf8NoBom)

    $t16MergedSc = Join-Path $t16Dir "merged_sc.jsonl"
    $t16MergedTw = Join-Path $t16Dir "merged_tw.jsonl"
    $t16Runtime = Join-Path $t16Dir "runtime_v3.json"
    $t16Stale = Join-Path $t16Dir "stale.json"

    & (Join-Path $bin "MergePatch.exe") `
        --auto $t16Auto `
        --overrides-tw $t16OvTw `
        --target-raw $t16TargetRaw `
        --old-text-assets (Join-Path $oldBeta "localized_text_assets.json") `
        --target-text-assets $t16TgtTa `
        --delta-only `
        --out-jsonl $t16MergedSc `
        --out-jsonl-tw $t16MergedTw `
        --out-runtime $t16Runtime `
        --out-stale $t16Stale
    if ($LASTEXITCODE -ne 0) { throw "TEST 16 FAILED: MergePatch dual-locale failed" }

    $rt16 = Get-Content $t16Runtime -Raw -Encoding UTF8 | ConvertFrom-Json
    $stale16 = Get-Content $t16Stale -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rt16.schema_version -ne 3) { throw "TEST 16 FAILED: Expected schema_version=3, got $($rt16.schema_version)" }
    if ($stale16.stale_rejected_count -ne 2) { throw "TEST 16 FAILED: Expected 2 TW stale rejections, got $($stale16.stale_rejected_count)" }
    foreach ($it in $stale16.items) {
        if ($it.layer -ne "override_tw") { throw "TEST 16 FAILED: Expected layer=override_tw, got $($it.layer)" }
    }
    if ($null -ne $rt16.zh_tw.by_id."ui.t16.same_tw") { throw "TEST 16 FAILED: delta-only should omit unchanged zh_tw entry" }
    if ($rt16.zh_tw.by_id."ui.t16.diff_tw" -ne "考驗" -or $rt16.zh_tw.by_id."ui.t16.new_tw" -ne "解鎖特質") {
        throw "TEST 16 FAILED: zh_tw.by_id missing expected diff_tw or new_tw"
    }
    if ($null -ne $rt16.zh_tw.by_id."ui.t16.stale_tw") { throw "TEST 16 FAILED: stale TW entry leaked into zh_tw.by_id" }
    if ($null -eq $rt16.zh_tw.text_assets.termsOfService -or $null -ne $rt16.zh_tw.text_assets.privacyPolicy) {
        throw "TEST 16 FAILED: zh_tw.text_assets EN-change guard failed"
    }

    # Test inject_ui_hardcoded.ps1 dual-locale injection
    $t16UiOv = Join-Path $t16Dir "ui_overrides.json"
    [System.IO.File]::WriteAllText($t16UiOv, (@{
        by_ui_text = @{ "Farming" = "农耕" }
        by_ui_named_text = @{ "Prefix|HOLD" = "长按" }
        zh_tw = @{
            by_ui_text = @{ "Farming" = "農耕" }
            by_ui_named_text = @{ "Prefix|HOLD" = "長按" }
        }
    } | ConvertTo-Json -Depth 5), $utf8NoBom)
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\inject_ui_hardcoded.ps1" -UiOverridesPath $t16UiOv -TargetPatchJsonPaths @($t16Runtime) | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 16 FAILED: inject_ui_hardcoded.ps1 failed" }
    $rt16AfterUi = Get-Content $t16Runtime -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rt16AfterUi.by_ui_text.Farming -ne "农耕" -or $rt16AfterUi.zh_tw.by_ui_text.Farming -ne "農耕" -or $rt16AfterUi.zh_tw.by_ui_named_text."Prefix|HOLD" -ne "長按") {
        throw "TEST 16 FAILED: Dual-locale UI injection mismatch"
    }

    # Validate clean merged_tw.jsonl + trap detection with ValidatePatch --locale zh_tw
    $t16Glossary = Join-Path $t16Dir "glossary_tw.json"
    [System.IO.File]::WriteAllText($t16Glossary, (@{
        terms = @(
            @{ en = "Crucible"; zh_cn = "试炼"; zh_tw = "考驗"; zh_tw_aliases = @(); strict = $true; lock_exact_tw = $false },
            @{ en = "Insight"; zh_cn = "洞察"; zh_tw = "洞察"; zh_tw_aliases = @(); strict = $true; lock_exact_tw = $true }
        )
    } | ConvertTo-Json -Depth 5), $utf8NoBom)

    & (Join-Path $bin "ValidatePatch.exe") --patch $t16MergedTw --glossary $t16Glossary --locale zh_tw --out-report (Join-Path $t16Dir "good_tw_report.json")
    if ($LASTEXITCODE -ne 0) { throw "TEST 16 FAILED: Clean merged_tw.jsonl failed ValidatePatch --locale zh_tw" }

    $t16BadTw = Join-Path $t16Dir "bad_tw.jsonl"
    $t16BadRep = Join-Path $t16Dir "bad_tw_report.json"
    [System.IO.File]::WriteAllLines($t16BadTw, @(
        '{"id":"t16.bad_ph","en":"Deal {0} damage.","zh_tw":"造成點傷害。","source_tier":"override_tw"}',
        '{"id":"t16.bad_style","en":"Gain 10% damage.","zh_tw":"傷害提高<style=Bogus>10%</style>。","source_tier":"override_tw"}',
        '{"id":"t16.bad_glossary","en":"Enter the Crucible.","zh_tw":"進入試煉。","source_tier":"override_tw"}',
        '{"id":"t16.bad_locked","en":"Insight","zh_tw":"詳情","source_tier":"override_tw"}',
        '{"id":"t16.bad_simp","en":"Test string.","zh_tw":"這是一條测试翻譯。","source_tier":"override_tw"}'
    ), $utf8NoBom)

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & (Join-Path $bin "ValidatePatch.exe") --patch $t16BadTw --glossary $t16Glossary --locale zh_tw --out-report $t16BadRep
    $t16Code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($t16Code -ne 2) { throw "TEST 16 FAILED: Expected exit code 2 on TW traps, got $t16Code" }
    $rep16 = Get-Content $t16BadRep -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rep16.new_structural_error_count -lt 2 -or $rep16.new_glossary_error_count -lt 2 -or $rep16.new_simplified_residue_error_count -lt 1) {
        throw "TEST 16 FAILED: Missing expected TW error counts (struct=$($rep16.new_structural_error_count), gloss=$($rep16.new_glossary_error_count), simp=$($rep16.new_simplified_residue_error_count))"
    }
    foreach ($tid in @("t16.bad_ph", "t16.bad_style", "t16.bad_glossary", "t16.bad_locked", "t16.bad_simp")) {
        $hit = $rep16.new_issues | Where-Object { $_.id -eq $tid -and $_.severity -eq "error" }
        if (-not $hit) { throw "TEST 16 FAILED: Trap $tid was NOT caught!" }
    }
    Write-Host "PASS: Test 16 (dual-locale MergePatch stale/delta/text_assets, UI injection, ValidatePatch --locale zh_tw structural/style/glossary/simplified-residue)"

    # ============================================================
    # TEST 17: Hidden Open Beta item backfill generator, priority, and QA
    # ============================================================
    Write-Host "`n=== TEST 17: Hidden Open Beta item backfill (name + desc + guards + QA) ==="
    $t17Dir = Join-Path $testRoot "t17_hidden_backfill"
    $t17Data = Join-Path $t17Dir "open_beta_data"
    New-Item -ItemType Directory -Force -Path (Join-Path $t17Data "diff"), (Join-Path $t17Data "experimental\text"), (Join-Path $t17Data "localization") | Out-Null

    $idOkName       = "00000000000000000000000000000001"
    $idOkDesc       = "00000000000000000000000000000002"
    $idReusedName   = "00000000000000000000000000000003"
    $idReusedDesc   = "00000000000000000000000000000004"
    $idMultiDesc    = "00000000000000000000000000000005"
    $idNonAssetDesc = "00000000000000000000000000000006"
    $idPhDesc       = "00000000000000000000000000000007"
    $idOfficialName = "00000000000000000000000000000008"
    $idNonEmptyEn   = "00000000000000000000000000000009"
    $idOverrideWin  = "0000000000000000000000000000000a"
    $idMissingInTgt = "0000000000000000000000000000000b"
    $idTransOnly    = "0000000000000000000000000000000c"

    $t17ItemsHeader = "state`tname`toldName`tkey`toldZh`toldEn`tdescKey"
    [System.IO.File]::WriteAllLines((Join-Path $t17Data "diff\items.tsv"), @(
        $t17ItemsHeader,
        "两版均有`tduelistPalms`tduelistPalms`t$idOkName`t决斗士护手`tDuelist Palms`t$idOkDesc",
        "两版均有`tlargeInsightPotion`tlargeAntidotePotion`t$idReusedName`t大瓶解毒药剂`tLarge Antidote Potion`t$idReusedDesc",
        "两版均有`tmultiItem`tmultiItem`t`t`t`t$idMultiDesc",
        "两版均有`tconcurrentItem`tconcurrentItem`t`t`t`t$idNonAssetDesc",
        "两版均有`tringPlaceholder`tringPlaceholder`t`t`t`t$idPhDesc",
        "两版均有`tofficialItem`tofficialItem`t$idOfficialName`t旧译名`tOld Name`t",
        "两版均有`tactiveEnItem`tactiveEnItem`t$idNonEmptyEn`t旧译名`tActive Name`t",
        "两版均有`toverrideItem`toverrideItem`t$idOverrideWin`t旧自动名`tOverride Name`t"
    ), $utf8NoBom)

    $t17CorrHeader = "id`tname`thidden`toldKey`tmethod`tmatch`tcandidates`toldZh`toldEn`tsource"
    [System.IO.File]::WriteAllLines((Join-Path $t17Data "experimental\text\correspondence.tsv"), @(
        $t17CorrHeader,
        "$idOkName`tName`t1`titems.test.duelist.Name`tasset`tguid`t{""items.test.duelist.Name"":[""guid""]}`t决斗士护手`tDuelist Palms`tduelistPalms",
        "$idOkDesc`tDescription`t1`titems.test.duelist.Description`tasset`tguid`t{""items.test.duelist.Description"":[""guid""]}`t第一行描述。 第二行<color=#F2E6BD>高亮</color>。`tLine one. Line two.`tduelistPalms",
        "$idReusedDesc`tDescription`t1`titems.test.antidote.Description`tasset`tguid`t{""items.test.antidote.Description"":[""guid""]}`t解毒描述`tAntidote desc`tlargeInsightPotion",
        "$idMultiDesc`tDescription`t1`titems.test.multi.Description`tasset`tguid`t{""a"":[""guid""],""b"":[""ref""]}`t多候选描述`tMulti desc`tmultiItem",
        "$idNonAssetDesc`tDescription`t1`titems.test.conc.Description`tconcurrent`tguid`t{""items.test.conc.Description"":[""guid""]}`t并发描述`tConc desc`tconcurrentItem",
        "$idPhDesc`tDescription`t1`titems.test.ph.Description`tasset`tguid`t{""items.test.ph.Description"":[""guid""]}`t...`t…`tringPlaceholder",
        "$idOverrideWin`tName`t1`titems.test.override.Name`tasset`tguid`t{""items.test.override.Name"":[""guid""]}`t旧自动名`tOverride Name`toverrideItem"
    ), $utf8NoBom)

    $t17Raw = Join-Path $t17Dir "target_raw.jsonl"
    [System.IO.File]::WriteAllLines($t17Raw, @(
        "{""asset_name"":""n1"",""id"":""$idOkName"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""d1"",""id"":""$idOkDesc"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""rn"",""id"":""$idReusedName"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""rd"",""id"":""$idReusedDesc"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""md"",""id"":""$idMultiDesc"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""nd"",""id"":""$idNonAssetDesc"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""pd"",""id"":""$idPhDesc"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""on"",""id"":""$idOfficialName"",""en"":"""",""zh_cn"":""官方已有译文"",""zh_tw"":""官方已有譯文""}",
        "{""asset_name"":""en"",""id"":""$idNonEmptyEn"",""en"":""Active Name"",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""ov"",""id"":""$idOverrideWin"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}",
        "{""asset_name"":""tr"",""id"":""$idTransOnly"",""en"":"""",""zh_cn"":"""",""zh_tw"":""""}"
    ), $utf8NoBom)
    Copy-Item -LiteralPath $t17Raw -Destination (Join-Path $t17Data "localization\localized_messages_raw.jsonl")

    $t17OldBeta = Join-Path $t17Dir "old_beta.jsonl"
    [System.IO.File]::WriteAllLines($t17OldBeta, @(
        '{ "id":"items.test.duelist.Name","zh_cn":"决斗士护手","zh_tw":"決鬥士護手" }',
        '{ "id":"items.test.duelist.Description","zh_cn":"第一行描述。\n第二行<color=#F2E6BD>高亮</color>。","zh_tw":"第一行描述。\n第二行<color=#F2E6BD>高亮</color>。" }',
        '{ "id":"items.test.override.Name","zh_cn":"旧自动名","zh_tw":"舊自動名" }'
    ), $utf8NoBom)

    $t17Backfill = Join-Path $t17Dir "hidden_items_backfill.jsonl"
    $t17Report = Join-Path $t17Dir "hidden_items_backfill_report.json"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\backfill_hidden_items.ps1" `
        -OpenBetaDataDir $t17Data `
        -TargetRawPath $t17Raw `
        -OldBetaPath $t17OldBeta `
        -OutJsonl $t17Backfill `
        -OutReport $t17Report | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 17 FAILED: backfill_hidden_items.ps1 failed" }

    $bfRep = Get-Content $t17Report -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($bfRep.names_added -ne 2 -or $bfRep.descriptions_added -ne 1) {
        throw "TEST 17 FAILED: Expected names_added=2, descriptions_added=1; got names=$($bfRep.names_added), descs=$($bfRep.descriptions_added)"
    }
    $bfRows = Get-Content $t17Backfill -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
    $descRow = $bfRows | Where-Object { $_.id -eq $idOkDesc }
    if ($null -eq $descRow -or $descRow.zh_cn -ne "第一行描述。`n第二行<color=#F2E6BD>高亮</color>。" -or $descRow.zh_tw -notmatch "第一行描述") {
        throw "TEST 17 FAILED: Newline or zh_tw recovery from old_beta failed"
    }

    # Append a missing-in-target stale ID + test override precedence in MergePatch
    [System.IO.File]::AppendAllLines($t17Backfill, [string[]]@(
        "{""id"":""$idMissingInTgt"",""kind"":""name"",""zh_cn"":""幽灵物品"",""zh_tw"":""幽靈物品""}",
        "{""id"":""$idOfficialName"",""kind"":""name"",""zh_cn"":""不应覆盖官中"",""zh_tw"":""不應覆蓋官中""}",
        "{""id"":""$idNonEmptyEn"",""kind"":""name"",""zh_cn"":""不应覆盖非空EN"",""zh_tw"":""不應覆蓋非空EN""}"
    ), $utf8NoBom)

    $t17Ov = Join-Path $t17Dir "overrides.jsonl"
    [System.IO.File]::WriteAllLines($t17Ov, @(
        "{""id"":""$idOverrideWin"",""en"":"""",""zh_cn"":""手工覆盖优先""}"
    ), $utf8NoBom)
    $t17OvTw = Join-Path $t17Dir "overrides_tw.jsonl"
    [System.IO.File]::WriteAllLines($t17OvTw, @(
        "{""id"":""$idOverrideWin"",""en"":"""",""zh_tw"":""手工覆蓋優先""}"
    ), $utf8NoBom)
    $t17Auto = Join-Path $t17Dir "auto.jsonl"
    [System.IO.File]::WriteAllText($t17Auto, "", $utf8NoBom)

    $t17Translated = Join-Path $t17Dir "hidden_items_translated.jsonl"
    [System.IO.File]::WriteAllLines($t17Translated, @(
        "{""id"":""$idOkName"",""kind"":""name"",""ref_en"":""Duelist Palms"",""zh_cn"":""不应覆盖首文件"",""zh_tw"":""不應覆蓋首文件""}",
        "{""id"":""$idTransOnly"",""kind"":""description"",""ref_en"":""Gain {0} Cerim Focus with <b>Style</b>."",""zh_cn"":""获得{0}点塞利姆专注与<b>风格</b>。"",""zh_tw"":""獲得{0}點賽里姆專注與<b>風格</b>。""}"
    ), $utf8NoBom)

    foreach ($mode in @("full", "delta")) {
        $mSc = Join-Path $t17Dir "merged_$mode.jsonl"
        $mTw = Join-Path $t17Dir "merged_tw_$mode.jsonl"
        $rtP = Join-Path $t17Dir "runtime_$mode.json"
        $stP = Join-Path $t17Dir "stale_$mode.json"
        $mArgs = @("--auto", $t17Auto, "--overrides", $t17Ov, "--overrides-tw", $t17OvTw, "--hidden-backfill", $t17Backfill, "--hidden-backfill", $t17Translated, "--target-raw", $t17Raw, "--out-jsonl", $mSc, "--out-jsonl-tw", $mTw, "--out-runtime", $rtP, "--out-stale", $stP)
        if ($mode -eq "delta") { $mArgs += "--delta-only" }
        & (Join-Path $bin "MergePatch.exe") @mArgs
        if ($LASTEXITCODE -ne 0) { throw "TEST 17 FAILED: MergePatch ($mode) failed" }
        $rt17 = Get-Content $rtP -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($rt17.by_id.$idOkName -ne "决斗士护手") { throw "TEST 17 FAILED ($mode): first --hidden-backfill did not win over second for idOkName" }
        if ($rt17.by_id.$idOkDesc -ne "第一行描述。`n第二行<color=#F2E6BD>高亮</color>。") { throw "TEST 17 FAILED ($mode): missing idOkDesc" }
        if ($rt17.by_id.$idTransOnly -ne "获得{0}点塞利姆专注与<b>风格</b>。") { throw "TEST 17 FAILED ($mode): second --hidden-backfill missing idTransOnly" }
        if ($rt17.by_id.$idOverrideWin -ne "手工覆盖优先") { throw "TEST 17 FAILED ($mode): override did not win" }
        if ($null -ne $rt17.by_id.$idOfficialName) { throw "TEST 17 FAILED ($mode): official zh_cn was overwritten!" }
        if ($null -ne $rt17.by_id.$idNonEmptyEn) { throw "TEST 17 FAILED ($mode): non-empty EN entry was overwritten!" }
        if ($null -ne $rt17.by_id.$idReusedName -or $null -ne $rt17.by_id.$idReusedDesc) { throw "TEST 17 FAILED ($mode): GUID reused item leaked!" }
        if ($null -ne $rt17.by_id.$idMultiDesc -or $null -ne $rt17.by_id.$idNonAssetDesc -or $null -ne $rt17.by_id.$idPhDesc) { throw "TEST 17 FAILED ($mode): low-confidence or placeholder desc leaked!" }
        if ($rt17.by_id_count -ne 4 -or $rt17.entry_count -ne 4 -or $rt17.by_en_count -ne 0) { throw "TEST 17 FAILED ($mode): unexpected counts id=$($rt17.by_id_count) entry=$($rt17.entry_count) en=$($rt17.by_en_count)" }
        $expectedTwCount = if ($mode -eq "full") { 5 } else { 4 }
        if ($rt17.zh_tw.by_id.$idOkName -ne "決鬥士護手" -or $rt17.zh_tw.by_id.$idTransOnly -ne "獲得{0}點賽里姆專注與<b>風格</b>。" -or $rt17.zh_tw.by_id.$idOverrideWin -ne "手工覆蓋優先" -or $rt17.zh_tw.by_id_count -ne $expectedTwCount) {
            throw "TEST 17 FAILED ($mode): zh_tw backfill mismatch (got $($rt17.zh_tw.by_id_count), expected $expectedTwCount)"
        }
        if ($mode -eq "full" -and $rt17.zh_tw.by_id.$idOfficialName -ne "官方已有譯文") {
            throw "TEST 17 FAILED (full): official zh_tw was overwritten or missing!"
        }
        if ($mode -eq "delta" -and $null -ne $rt17.zh_tw.by_id.$idOfficialName) {
            throw "TEST 17 FAILED (delta): official zh_tw leaked into delta!"
        }
        $mScRows = Get-Content $mSc -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
        $trScRow = $mScRows | Where-Object { $_.id -eq $idTransOnly }
        if ($null -eq $trScRow -or $trScRow.en -ne "" -or $trScRow.ref_en -ne "Gain {0} Cerim Focus with <b>Style</b>.") {
            throw "TEST 17 FAILED ($mode): ref_en propagation or en='' invariant failed on merged SC jsonl"
        }
        $mTwRows = Get-Content $mTw -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json }
        $trTwRow = $mTwRows | Where-Object { $_.id -eq $idTransOnly }
        if ($null -eq $trTwRow -or $trTwRow.en -ne "" -or $trTwRow.ref_en -ne "Gain {0} Cerim Focus with <b>Style</b>.") {
            throw "TEST 17 FAILED ($mode): ref_en propagation or en='' invariant failed on merged TW jsonl"
        }
    }

    # ValidatePatch on clean merged hidden_item_backfill rows (with and without ref_en) + traps
    $t17Gloss = Join-Path $t17Dir "t17_glossary.json"
    [System.IO.File]::WriteAllText($t17Gloss, (@{
        terms = @(
            @{ en = "Cerim"; zh_cn = "塞利姆"; zh_tw = "賽里姆"; strict = $true },
            @{ en = "Focus"; zh_cn = "专注"; zh_tw = "專注"; strict = $true }
        )
    } | ConvertTo-Json -Depth 5), $utf8NoBom)
    & (Join-Path $bin "ValidatePatch.exe") --patch (Join-Path $t17Dir "merged_delta.jsonl") --glossary $t17Gloss --out-report (Join-Path $t17Dir "qa_sc_good.json")
    if ($LASTEXITCODE -ne 0) { throw "TEST 17 FAILED: clean hidden_item_backfill SC failed ValidatePatch" }
    & (Join-Path $bin "ValidatePatch.exe") --patch (Join-Path $t17Dir "merged_tw_delta.jsonl") --glossary $t17Gloss --locale zh_tw --out-report (Join-Path $t17Dir "qa_tw_good.json")
    if ($LASTEXITCODE -ne 0) { throw "TEST 17 FAILED: clean hidden_item_backfill TW failed ValidatePatch" }

    $t17Bad = Join-Path $t17Dir "bad_hidden.jsonl"
    $t17BadRep = Join-Path $t17Dir "qa_bad.json"
    [System.IO.File]::WriteAllLines($t17Bad, @(
        '{"id":"000000000000000000000000000000ff","en":"","zh_cn":"未闭合<color=#F2E6BD>标签","source_tier":"hidden_item_backfill"}',
        '{"id":"000000000000000000000000000000fe","en":"","zh_cn":"非法颜色<color=lightblue>标签</color>","source_tier":"hidden_item_backfill"}',
        '{"id":"000000000000000000000000000000fd","en":"","ref_en":"Gain {0} Focus.","zh_cn":"获得专注。","source_tier":"hidden_item_backfill"}',
        '{"id":"000000000000000000000000000000fc","en":"","ref_en":"<b>Bold</b> Focus.","zh_cn":"粗体专注。","source_tier":"hidden_item_backfill"}',
        '{"id":"000000000000000000000000000000fb","en":"","ref_en":"Cerim artifact.","zh_cn":"赛利姆遗物。","source_tier":"hidden_item_backfill"}'
    ), $utf8NoBom)
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & (Join-Path $bin "ValidatePatch.exe") --patch $t17Bad --glossary $t17Gloss --out-report $t17BadRep
    $t17BadCode = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($t17BadCode -ne 2) { throw "TEST 17 FAILED: broken hidden_item_backfill tags/ref_en must fail ValidatePatch (got $t17BadCode)" }
    $rep17Bad = Get-Content $t17BadRep -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($tid in @(
        "000000000000000000000000000000ff",
        "000000000000000000000000000000fe",
        "000000000000000000000000000000fd",
        "000000000000000000000000000000fc",
        "000000000000000000000000000000fb"
    )) {
        $hit = $rep17Bad.new_issues | Where-Object { $_.id -eq $tid -and $_.severity -eq "error" }
        if (-not $hit) { throw "TEST 17 FAILED: Trap $tid was NOT caught!" }
    }
    Write-Host "PASS: Test 17 (hidden item backfill generator, multi-file precedence, ref_en propagation/QA, guards)"

    # ============================================================
    # TEST 18: v0.3.6 patch_version, SteamDeck launch option, and 8-file Standalone Zip Manifest
    # ============================================================
    Write-Host "`n=== TEST 18: v0.3.6 patch_version, player_tools text & 8-file release zip manifest ==="
    $t18Dir = Join-Path $testRoot "t18_v034"
    $t18MpDir = Join-Path $t18Dir "merge_patch"
    New-Item -ItemType Directory -Force -Path $t18MpDir | Out-Null

    $t18Auto = Join-Path $t18MpDir "auto.jsonl"
    $t18Raw = Join-Path $t18MpDir "target_raw.jsonl"
    $t18OvTw = Join-Path $t18MpDir "overrides_tw.jsonl"
    $t18UiOv = Join-Path $t18MpDir "ui_overrides.json"
    [System.IO.File]::WriteAllLines($t18Auto, @(
        '{"id":"ui.t18.k1","en":"Hello","zh_cn":"你好","tier":"auto_matched"}'
    ), $utf8NoBom)
    [System.IO.File]::WriteAllLines($t18Raw, @(
        '{"asset_name":"k1","id":"ui.t18.k1","en":"Hello","zh_cn":"你好","zh_tw":""}'
    ), $utf8NoBom)
    [System.IO.File]::WriteAllLines($t18OvTw, @(
        '{"id":"ui.t18.k1","en":"Hello","zh_tw":"你好"}'
    ), $utf8NoBom)
    [System.IO.File]::WriteAllText($t18UiOv, (@{
        by_ui_text = @{ "Play" = "开始" }
        by_ui_named_text = @{ "Btn|OK" = "确认" }
        zh_tw = @{
            by_ui_text = @{ "Play" = "開始" }
            by_ui_named_text = @{ "Btn|OK" = "確認" }
        }
    } | ConvertTo-Json -Depth 5), $utf8NoBom)

    $t18RtVer = Join-Path $t18MpDir "runtime_ver.json"
    $t18RtNoVer = Join-Path $t18MpDir "runtime_nover.json"
    & (Join-Path $bin "MergePatch.exe") `
        --auto $t18Auto --overrides-tw $t18OvTw --target-raw $t18Raw --delta-only --patch-version v9.9.9 `
        --out-jsonl (Join-Path $t18MpDir "merged_ver.jsonl") --out-runtime $t18RtVer | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 18 FAILED: MergePatch --patch-version v9.9.9 failed" }
    & (Join-Path $bin "MergePatch.exe") `
        --auto $t18Auto --overrides-tw $t18OvTw --target-raw $t18Raw --delta-only `
        --out-jsonl (Join-Path $t18MpDir "merged_nover.jsonl") --out-runtime $t18RtNoVer | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 18 FAILED: MergePatch without --patch-version failed" }

    $mpVerObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($t18RtVer, $utf8NoBom))
    $mpNoVerObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($t18RtNoVer, $utf8NoBom))
    if ([string]$mpVerObj["patch_version"] -ne "v9.9.9") {
        throw "TEST 18 FAILED: Expected MergePatch --patch-version v9.9.9, got '$($mpVerObj["patch_version"])'"
    }
    if ($null -ne $mpNoVerObj["patch_version"]) {
        throw "TEST 18 FAILED: MergePatch without --patch-version should omit patch_version"
    }

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\inject_ui_hardcoded.ps1" `
        -UiOverridesPath $t18UiOv -TargetPatchJsonPaths @($t18RtVer) | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "TEST 18 FAILED: inject_ui_hardcoded.ps1 failed on v9.9.9 JSON" }
    $t18InjectedRaw = [System.IO.File]::ReadAllText($t18RtVer, $utf8NoBom)
    if (-not $t18InjectedRaw.Contains('"patch_version":"v9.9.9"')) {
        throw "TEST 18 FAILED: inject_ui_hardcoded.ps1 did not emit/preserve `"patch_version`":`"v9.9.9`""
    }
    $t18InjectedObj = [Newtonsoft.Json.Linq.JObject]::Parse($t18InjectedRaw)
    if ([string]$t18InjectedObj["by_ui_text"]["Play"] -ne "开始" -or [string]$t18InjectedObj["zh_tw"]["by_ui_text"]["Play"] -ne "開始") {
        throw "TEST 18 FAILED: inject_ui_hardcoded.ps1 failed to inject UI entries while preserving patch_version"
    }

    # Player tools: plain-text SteamDeck启动选项_点开复制.txt only (0 .bat / .sh scripts)
    $playerToolsDir = Join-Path $root "mod\assets\player_tools"
    $txtSrc = Join-Path $playerToolsDir "SteamDeck启动选项_点开复制.txt"
    if (-not (Test-Path -LiteralPath $txtSrc -PathType Leaf)) {
        throw "TEST 18 FAILED: Missing $txtSrc"
    }
    $strayScripts = @(Get-ChildItem -LiteralPath $playerToolsDir -File | Where-Object { $_.Extension -in @(".bat", ".sh") })
    if ($strayScripts.Count -gt 0) {
        $names = ($strayScripts | ForEach-Object { $_.Name }) -join ", "
        throw "TEST 18 FAILED: Unexpected executable script(s) in ${playerToolsDir}: $names"
    }

    $txtBytes = [System.IO.File]::ReadAllBytes($txtSrc)
    if ($txtBytes.Length -ge 3 -and $txtBytes[0] -eq 0xEF -and $txtBytes[1] -eq 0xBB -and $txtBytes[2] -eq 0xBF) {
        throw "TEST 18 FAILED: SteamDeck启动选项_点开复制.txt must be UTF-8 without BOM"
    }
    $txtLines = [System.IO.File]::ReadAllLines($txtSrc, $utf8NoBom)
    if ($txtLines.Count -lt 1 -or $txtLines[0] -cne 'WINEDLLOVERRIDES="version=n,b" %command%') {
        throw "TEST 18 FAILED: SteamDeck启动选项_点开复制.txt line 1 mismatch: '$($txtLines[0])'"
    }

    # Packaged v0.3.6 standalone zip manifest check (exact 8 files, 0 .bat/.sh)
    $v036ZipPath = Join-Path $root "mod\dist\NRFW_OpenBeta_ZH_v0.3.6_Standalone.zip"
    if (-not (Test-Path -LiteralPath $v036ZipPath -PathType Leaf)) {
        throw "TEST 18 FAILED: Packaged zip missing at $v036ZipPath"
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $expectedZipFiles = @(
        "version.dll",
        "runtime_patch_delta.json",
        "使用说明.txt",
        "示例图.png",
        "[极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png",
        "SteamDeck启动选项_点开复制.txt",
        "NRFW_OpenBeta_ZH_v0.3.6_Guide.pdf",
        "NRFW_OpenBeta_ZH_v0.3.6_Guide_4K.png"
    )
    $zipArchive = [System.IO.Compression.ZipFile]::OpenRead($v036ZipPath)
    try {
        $entryMap = @{}
        $scriptEntries = @()
        foreach ($ent in $zipArchive.Entries) {
            $entryMap[$ent.FullName] = $ent
            if ($ent.FullName -match '\.(bat|sh)$') {
                $scriptEntries += $ent.FullName
            }
        }
        if ($scriptEntries.Count -gt 0) {
            throw "TEST 18 FAILED: Zip $v036ZipPath must NOT contain .bat/.sh files, found: $($scriptEntries -join ', ')"
        }
        if ($zipArchive.Entries.Count -ne $expectedZipFiles.Count) {
            $actualNames = ($zipArchive.Entries | ForEach-Object { $_.FullName } | Sort-Object) -join ", "
            throw "TEST 18 FAILED: Expected exactly $($expectedZipFiles.Count) zip entries, got $($zipArchive.Entries.Count): [$actualNames]"
        }
        foreach ($reqName in $expectedZipFiles) {
            if (-not $entryMap.ContainsKey($reqName)) {
                throw "TEST 18 FAILED: Zip $v036ZipPath missing required entry '$reqName'"
            }
            if ($entryMap[$reqName].Length -le 0) {
                throw "TEST 18 FAILED: Zip entry '$reqName' has 0 bytes"
            }
        }
        foreach ($staged in @($proxyDll, $bundleJson)) {
            $name = [System.IO.Path]::GetFileName($staged)
            $stream = $entryMap[$name].Open()
            try { $packedHash = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
            finally { $stream.Dispose() }
            if ($packedHash -ne (Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash) {
                throw "TEST 18 FAILED: Packaged $name differs from the tested standalone bundle"
            }
        }
    }
    finally {
        $zipArchive.Dispose()
    }
    Write-Host "PASS: Test 18 (MergePatch --patch-version + inject_ui_hardcoded, SteamDeck启动选项_点开复制.txt line 1, v0.3.6 zip exact 8/8 non-script entries & 0 .bat/.sh)"

    # ============================================================
    # TEST 19: Live Runtime MelonLoader 0.7.x IAT-Clobber Coexistence Fallback
    # ============================================================
    Write-Host "`n=== TEST 19: Live runtime MelonLoader 0.7.x IAT-clobber coexistence fallback ==="
    if ($zigExe) {
        $t19Dir = Join-Path $testRoot "t19_melon_coexist"
        New-Item -ItemType Directory -Force -Path $t19Dir | Out-Null
        Copy-Item -Force $proxyDll (Join-Path $t19Dir "version.dll")
        [System.IO.File]::WriteAllText(
            (Join-Path $t19Dir "runtime_patch_delta.json"),
            '{"schema_version":3,"patch_version":"v0.3.4","by_id":{"test.key":"测试"},"text_assets":{},"by_ui_text":{},"by_ui_named_text":{},"zh_tw":{"by_id":{},"text_assets":{},"by_ui_text":{},"by_ui_named_text":{}}}',
            $utf8NoBom
        )

        $gaSrc = Join-Path $t19Dir "mock_ga.c"
        $gaDll = Join-Path $t19Dir "GameAssembly.dll"
        $gaCode = @'
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stddef.h>

static volatile LONG g_mainTid = 0;
static volatile LONG g_initCalls = 0;
static volatile LONG g_initTid = 0;
static volatile LONG g_realIl2CppInitCalled = 0;
static const void* g_assemblies[1] = { (const void*)(uintptr_t)0x2222 };

__declspec(dllexport) void MockGaSetMainThread(DWORD tid) {
    InterlockedExchange(&g_mainTid, (LONG)tid);
}
__declspec(dllexport) LONG MockGaGetInitCalls(void) {
    return InterlockedCompareExchange(&g_initCalls, 0, 0);
}
__declspec(dllexport) DWORD MockGaGetInitTid(void) {
    return (DWORD)InterlockedCompareExchange(&g_initTid, 0, 0);
}
__declspec(dllexport) LONG MockGaWasRealInitCalled(void) {
    return InterlockedCompareExchange(&g_realIl2CppInitCalled, 0, 0);
}

__declspec(dllexport) uintptr_t il2cpp_init(const char* name) {
    (void)name;
    InterlockedExchange(&g_realIl2CppInitCalled, 1);
    return 1;
}
__declspec(dllexport) void* il2cpp_domain_get(void) { return (void*)(uintptr_t)0x1111; }
__declspec(dllexport) const void** il2cpp_domain_get_assemblies(const void* dom, size_t* size) {
    (void)dom;
    if (size) *size = 1;
    return g_assemblies;
}
__declspec(dllexport) const void* il2cpp_assembly_get_image(const void* a) {
    (void)a;
    return (const void*)(uintptr_t)0x3333;
}
__declspec(dllexport) const char* il2cpp_image_get_name(const void* img) {
    (void)img;
    return "__forsaken.dll";
}
__declspec(dllexport) void* il2cpp_thread_current(void) {
    DWORD mainTid = (DWORD)InterlockedCompareExchange(&g_mainTid, 0, 0);
    return (mainTid != 0 && GetCurrentThreadId() == mainTid) ? (void*)(uintptr_t)0x4444 : NULL;
}
__declspec(dllexport) void* il2cpp_class_from_name(const void* img, const char* ns, const char* name) {
    (void)img; (void)ns; (void)name;
    InterlockedCompareExchange(&g_initTid, (LONG)GetCurrentThreadId(), 0);
    InterlockedIncrement(&g_initCalls);
    return NULL;
}
__declspec(dllexport) void* il2cpp_class_get_parent(void* c) { (void)c; return NULL; }
__declspec(dllexport) const void* il2cpp_class_get_methods(void* c, void** it) { (void)c; (void)it; return NULL; }
__declspec(dllexport) void* il2cpp_class_get_fields(void* c, void** it) { (void)c; (void)it; return NULL; }
__declspec(dllexport) void* il2cpp_class_get_field_from_name(void* c, const char* n) { (void)c; (void)n; return NULL; }
__declspec(dllexport) int il2cpp_class_is_valuetype(const void* c) { (void)c; return 0; }
__declspec(dllexport) int32_t il2cpp_class_value_size(void* c, uint32_t* align) { (void)c; if (align) *align = 0; return 0; }
__declspec(dllexport) const char* il2cpp_field_get_name(void* f) { (void)f; return ""; }
__declspec(dllexport) size_t il2cpp_field_get_offset(void* f) { (void)f; return 0; }
__declspec(dllexport) int32_t il2cpp_field_get_flags(void* f) { (void)f; return 0; }
__declspec(dllexport) const void* il2cpp_field_get_type(void* f) { (void)f; return NULL; }
__declspec(dllexport) void il2cpp_field_static_get_value(void* f, void* v) { (void)f; (void)v; }
__declspec(dllexport) int il2cpp_type_get_type(const void* t) { (void)t; return 0; }
__declspec(dllexport) const char* il2cpp_method_get_name(const void* m) { (void)m; return ""; }
__declspec(dllexport) uint32_t il2cpp_method_get_flags(const void* m, uint32_t* ifl) { (void)m; if (ifl) *ifl = 0; return 0; }
__declspec(dllexport) uint32_t il2cpp_method_get_param_count(const void* m) { (void)m; return 0; }
__declspec(dllexport) const void* il2cpp_method_get_param(const void* m, uint32_t i) { (void)m; (void)i; return NULL; }
__declspec(dllexport) const char* il2cpp_method_get_param_name(const void* m, uint32_t i) { (void)m; (void)i; return ""; }
__declspec(dllexport) const uint16_t* il2cpp_string_chars(void* s) { (void)s; return L""; }
__declspec(dllexport) int32_t il2cpp_string_length(void* s) { (void)s; return 0; }
__declspec(dllexport) void* il2cpp_string_new_utf16(const uint16_t* s, int32_t len) { (void)s; (void)len; return (void*)(uintptr_t)0x5555; }
__declspec(dllexport) void* il2cpp_object_get_class(void* o) { (void)o; return (void*)(uintptr_t)0x6666; }
__declspec(dllexport) uintptr_t il2cpp_gchandle_new_weakref(void* o, int t) { (void)o; (void)t; return 1; }
__declspec(dllexport) void* il2cpp_gchandle_get_target(uintptr_t h) { (void)h; return NULL; }
__declspec(dllexport) void il2cpp_gchandle_free(uintptr_t h) { (void)h; }
'@
        [System.IO.File]::WriteAllText($gaSrc, $gaCode, $utf8NoBom)
        & $zigExe cc -target x86_64-windows-gnu -mcpu=x86_64 -shared -O2 $gaSrc -lkernel32 -o $gaDll
        if ($LASTEXITCODE -ne 0) { throw "TEST 19 FAILED: Could not compile mock GameAssembly.dll" }

        $upSrc = Join-Path $t19Dir "mock_up.c"
        $upDll = Join-Path $t19Dir "UnityPlayer.dll"
        $upCode = @'
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

__declspec(dllexport) FARPROC UpResolveProc(HMODULE mod, LPCSTR name) {
    return GetProcAddress(mod, name);
}

__declspec(dllexport) BOOL UpPumpOnce(void) {
    MSG msg;
    return PeekMessageW(&msg, NULL, 0, 0, PM_NOREMOVE);
}
'@
        [System.IO.File]::WriteAllText($upSrc, $upCode, $utf8NoBom)
        & $zigExe cc -target x86_64-windows-gnu -mcpu=x86_64 -shared -O2 $upSrc -lkernel32 -luser32 -o $upDll
        if ($LASTEXITCODE -ne 0) { throw "TEST 19 FAILED: Could not compile mock UnityPlayer.dll" }

        $hostSrc = Join-Path $t19Dir "mock_host.c"
        $hostExe = Join-Path $t19Dir "NoRestForTheWicked.exe"
        $hostCode = @'
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef FARPROC (*FnUpResolveProc)(HMODULE, LPCSTR);
typedef BOOL (*FnUpPumpOnce)(void);
typedef void (*FnMockGaSetMainThread)(DWORD);
typedef LONG (*FnMockGaGetInitCalls)(void);
typedef DWORD (*FnMockGaGetInitTid)(void);
typedef LONG (*FnMockGaWasRealInitCalled)(void);
typedef uintptr_t (*FnIl2CppInit)(const char*);

static volatile LONG g_melonGetProcCalls = 0;

static FARPROC WINAPI MockMelon_GetProcAddress(HMODULE hMod, LPCSTR lpProcName) {
    InterlockedIncrement(&g_melonGetProcCalls);
    return GetProcAddress(hMod, lpProcName);
}

static void** FindIatSlot(HMODULE mod, const char* targetDll, const char* targetFunc) {
    uint8_t* base = (uint8_t*)mod;
    IMAGE_DOS_HEADER* dos = (IMAGE_DOS_HEADER*)base;
    IMAGE_NT_HEADERS64* nt = (IMAGE_NT_HEADERS64*)(base + dos->e_lfanew);
    IMAGE_DATA_DIRECTORY impDir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (!impDir.VirtualAddress) return NULL;
    IMAGE_IMPORT_DESCRIPTOR* desc = (IMAGE_IMPORT_DESCRIPTOR*)(base + impDir.VirtualAddress);
    while (desc->Name) {
        const char* dllName = (const char*)(base + desc->Name);
        if (_stricmp(dllName, targetDll) == 0 && desc->OriginalFirstThunk && desc->FirstThunk) {
            IMAGE_THUNK_DATA64* orig = (IMAGE_THUNK_DATA64*)(base + desc->OriginalFirstThunk);
            IMAGE_THUNK_DATA64* iat = (IMAGE_THUNK_DATA64*)(base + desc->FirstThunk);
            while (orig->u1.AddressOfData) {
                if (!IMAGE_SNAP_BY_ORDINAL64(orig->u1.Ordinal)) {
                    IMAGE_IMPORT_BY_NAME* ibn = (IMAGE_IMPORT_BY_NAME*)(base + orig->u1.AddressOfData);
                    if (strcmp((const char*)ibn->Name, targetFunc) == 0) {
                        return (void**)&iat->u1.Function;
                    }
                }
                ++orig;
                ++iat;
            }
        }
        ++desc;
    }
    return NULL;
}

static int FileContainsStr(const WCHAR* path, const char* needle) {
    HANDLE f = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (f == INVALID_HANDLE_VALUE) return 0;
    DWORD sz = GetFileSize(f, NULL);
    if (sz == INVALID_FILE_SIZE || sz == 0 || sz > 1024 * 1024) {
        CloseHandle(f);
        return 0;
    }
    char* buf = (char*)HeapAlloc(GetProcessHeap(), 0, sz + 1);
    if (!buf) {
        CloseHandle(f);
        return 0;
    }
    DWORD rd = 0;
    int found = 0;
    if (ReadFile(f, buf, sz, &rd, NULL) && rd > 0) {
        buf[rd] = '\0';
        if (strstr(buf, needle) != NULL) found = 1;
    }
    HeapFree(GetProcessHeap(), 0, buf);
    CloseHandle(f);
    return found;
}

static DWORD WINAPI WorkerPumpThread(LPVOID param) {
    FnUpPumpOnce pump = (FnUpPumpOnce)param;
    for (int i = 0; i < 6; ++i) {
        pump();
        Sleep(25);
    }
    return 0;
}

int main(void) {
    HMODULE up = LoadLibraryW(L"UnityPlayer.dll");
    if (!up) { fprintf(stderr, "Failed to load mock UnityPlayer.dll\n"); return 1; }
    FnUpResolveProc upResolve = (FnUpResolveProc)(void*)GetProcAddress(up, "UpResolveProc");
    FnUpPumpOnce upPump = (FnUpPumpOnce)(void*)GetProcAddress(up, "UpPumpOnce");
    if (!upResolve || !upPump) { fprintf(stderr, "Missing mock UnityPlayer exports\n"); return 2; }

    void** pGetProcSlot = FindIatSlot(up, "KERNEL32.dll", "GetProcAddress");
    void** pPeekWSlot = FindIatSlot(up, "USER32.dll", "PeekMessageW");
    if (!pGetProcSlot || !pPeekWSlot) {
        fprintf(stderr, "Failed to locate UnityPlayer IAT slots (getProc=%p peekW=%p)\n", (void*)pGetProcSlot, (void*)pPeekWSlot);
        return 3;
    }
    void* realGetProc = *pGetProcSlot;
    void* realPeekW = *pPeekWSlot;

    // Load our standalone version.dll while UnityPlayer.dll is already loaded (before GameAssembly.dll)
    HMODULE ver = LoadLibraryW(L"version.dll");
    if (!ver) { fprintf(stderr, "Failed to load version.dll: %lu\n", GetLastError()); return 4; }
    WCHAR verPath[MAX_PATH] = {0};
    GetModuleFileNameW(ver, verPath, MAX_PATH);
    if (wcsstr(verPath, L"t19_melon_coexist") == NULL) {
        fprintf(stderr, "Did not load local version.dll\n");
        return 5;
    }

    // Verify unconditional bootstrap IAT hooks on UnityPlayer.dll (both GetProcAddress and PeekMessageW)
    if (*pGetProcSlot == realGetProc) {
        fprintf(stderr, "version.dll did not patch UnityPlayer.dll GetProcAddress IAT\n");
        return 6;
    }
    if (*pPeekWSlot == realPeekW) {
        fprintf(stderr, "version.dll did not unconditionally patch UnityPlayer.dll PeekMessageW IAT\n");
        return 7;
    }

    // Wait for JsonLoaderThread to finish loading runtime_patch_delta.json
    int patchReady = 0;
    for (int i = 0; i < 300; ++i) {
        if (FileContainsStr(L"nrfw_zh_patch.log", "[Patch] Loaded")) {
            patchReady = 1;
            break;
        }
        Sleep(10);
    }
    if (!patchReady) {
        fprintf(stderr, "Timed out waiting for [Patch] Loaded in nrfw_zh_patch.log\n");
        return 8;
    }

    // Simulate MelonLoader 0.7.x plthook_replace clobbering UnityPlayer.dll's GetProcAddress IAT slot
    DWORD oldProt = 0;
    if (!VirtualProtect(pGetProcSlot, sizeof(void*), PAGE_READWRITE, &oldProt)) {
        fprintf(stderr, "VirtualProtect failed\n");
        return 9;
    }
    *pGetProcSlot = (void*)&MockMelon_GetProcAddress;
    DWORD dummyProt = 0;
    VirtualProtect(pGetProcSlot, sizeof(void*), oldProt, &dummyProt);

    // Load mock GameAssembly.dll and bind main thread ID
    HMODULE ga = LoadLibraryW(L"GameAssembly.dll");
    if (!ga) { fprintf(stderr, "Failed to load mock GameAssembly.dll\n"); return 10; }
    FnMockGaSetMainThread gaSetMain = (FnMockGaSetMainThread)(void*)GetProcAddress(ga, "MockGaSetMainThread");
    FnMockGaGetInitCalls gaInitCalls = (FnMockGaGetInitCalls)(void*)GetProcAddress(ga, "MockGaGetInitCalls");
    FnMockGaGetInitTid gaInitTid = (FnMockGaGetInitTid)(void*)GetProcAddress(ga, "MockGaGetInitTid");
    FnMockGaWasRealInitCalled gaRealInit = (FnMockGaWasRealInitCalled)(void*)GetProcAddress(ga, "MockGaWasRealInitCalled");
    if (!gaSetMain || !gaInitCalls || !gaInitTid || !gaRealInit) {
        fprintf(stderr, "Missing mock GameAssembly helpers\n");
        return 11;
    }
    DWORD mainTid = GetCurrentThreadId();
    gaSetMain(mainTid);

    // Simulate UnityPlayer calling GetProcAddress("il2cpp_init") -> clobbered by MelonLoader, bypassing Fast Path!
    FnIl2CppInit initFn = (FnIl2CppInit)(void*)upResolve(ga, "il2cpp_init");
    if (!initFn || InterlockedCompareExchange(&g_melonGetProcCalls, 0, 0) == 0) {
        fprintf(stderr, "MelonLoader GetProcAddress override did not intercept UpResolveProc\n");
        return 12;
    }
    initFn("IL2CPP Root Domain");
    if (gaRealInit() != 1 || gaInitCalls() != 0) {
        fprintf(stderr, "Expected Fast Path to be bypassed when MelonLoader clobbers GetProcAddress\n");
        return 13;
    }

    // (a) Unattached worker thread calling UnityPlayer PeekMessageW must NOT trigger premature init
    HANDLE hWorker = CreateThread(NULL, 0, WorkerPumpThread, (LPVOID)upPump, 0, NULL);
    if (!hWorker) { fprintf(stderr, "CreateThread failed\n"); return 14; }
    WaitForSingleObject(hWorker, 5000);
    CloseHandle(hWorker);
    if (gaInitCalls() != 0) {
        fprintf(stderr, "Premature init triggered on unattached worker thread (tid=%lu)\n", (unsigned long)gaInitTid());
        return 15;
    }
    if (FileContainsStr(L"nrfw_zh_patch.log", "[Init] Fallback via main-thread message pump")) {
        fprintf(stderr, "Fallback init log emitted prematurely during worker thread pump\n");
        return 16;
    }

    // (b) Create UnityWndClass on main thread and call UnityPlayer PeekMessageW -> MUST trigger fallback init!
    HINSTANCE hInst = GetModuleHandleW(NULL);
    WNDCLASSW wc;
    memset(&wc, 0, sizeof(wc));
    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = hInst;
    wc.lpszClassName = L"UnityWndClass";
    if (!RegisterClassW(&wc)) {
        fprintf(stderr, "RegisterClassW failed: %lu\n", GetLastError());
        return 17;
    }
    HWND hwnd = CreateWindowExW(0, L"UnityWndClass", L"MockUnity", WS_OVERLAPPEDWINDOW, 0, 0, 100, 100, NULL, NULL, hInst, NULL);
    if (!hwnd) {
        fprintf(stderr, "CreateWindowExW failed: %lu\n", GetLastError());
        return 18;
    }

    for (int i = 0; i < 40 && gaInitCalls() == 0; ++i) {
        upPump();
        if (gaInitCalls() == 0) Sleep(20);
    }

    if (gaInitCalls() <= 0) {
        fprintf(stderr, "Main-thread PeekMessageW fallback did not trigger init\n");
        return 19;
    }
    if (gaInitTid() != mainTid) {
        fprintf(stderr, "Fallback init ran on wrong thread: got=%lu expected=%lu\n", (unsigned long)gaInitTid(), (unsigned long)mainTid);
        return 20;
    }
    if (*pGetProcSlot != (void*)&MockMelon_GetProcAddress) {
        fprintf(stderr, "RestoreLoaderIatHooks clobbered MelonLoader's GetProcAddress IAT slot!\n");
        return 21;
    }

    DestroyWindow(hwnd);
    UnregisterClassW(L"UnityWndClass", hInst);

    // Unload version.dll and verify clean watchdog exit + safe IAT restoration
    FreeLibrary(ver);
    if (*pGetProcSlot != (void*)&MockMelon_GetProcAddress) {
        fprintf(stderr, "RestoreAllIatHooks clobbered MelonLoader's GetProcAddress IAT slot on unload!\n");
        return 22;
    }
    if (*pPeekWSlot != realPeekW) {
        fprintf(stderr, "RestoreAllIatHooks failed to restore UnityPlayer.dll PeekMessageW IAT slot\n");
        return 23;
    }

    printf("Coexist OK: mainTid=%lu initCalls=%ld melonGetProcCalls=%ld\n",
           (unsigned long)mainTid, (long)gaInitCalls(), (long)InterlockedCompareExchange(&g_melonGetProcCalls, 0, 0));
    FreeLibrary(ga);
    FreeLibrary(up);
    return 0;
}
'@
        [System.IO.File]::WriteAllText($hostSrc, $hostCode, $utf8NoBom)
        & $zigExe cc -target x86_64-windows-gnu -mcpu=x86_64 -O2 $hostSrc -lkernel32 -luser32 -o $hostExe
        if ($LASTEXITCODE -ne 0) { throw "TEST 19 FAILED: Could not compile mock NoRestForTheWicked.exe" }

        Push-Location $t19Dir
        try {
            $t19Out = & $hostExe
            if ($LASTEXITCODE -ne 0) { throw "TEST 19 FAILED: Coexistence host exited $LASTEXITCODE ($t19Out)" }
            Write-Host "    $t19Out"
        } finally {
            Pop-Location
        }

        $t19LogPath = Join-Path $t19Dir "nrfw_zh_patch.log"
        if (-not (Test-Path $t19LogPath)) { throw "TEST 19 FAILED: nrfw_zh_patch.log was not created" }
        $t19Log = [System.IO.File]::ReadAllText($t19LogPath, [System.Text.Encoding]::UTF8)
        if ($t19Log -notmatch '\[Window\] Bootstrap message-pump IAT status: patched=1 hooks=1 \(PeekMessageW=1') {
            throw "TEST 19 FAILED: Startup log missing unconditional PeekMessageW IAT hook status"
        }
        if ($t19Log -notmatch '\[Init\] Fallback via main-thread message pump \(MelonLoader/proxy coexistence; tid=\d+, hasUnityWnd=1, asms=1\)') {
            throw "TEST 19 FAILED: Log missing expected '[Init] Fallback via main-thread message pump (... hasUnityWnd=1, asms=1)' entry"
        }
        if ($t19Log -match 'Subclassed UnityWndClass|Press F8') {
            throw "TEST 19 FAILED: Log unexpectedly references removed WndProc subclassing or F8 hotkey"
        }
        Write-Host "PASS: Test 19 (live MelonLoader 0.7.x GetProcAddress IAT-clobber fallback, worker-thread guard, main-thread UnityWndClass init, non-clobbering IAT restore)"
    } else {
        Write-Warning "SKIP: Test 19 (zig.exe not found)"
    }

    Write-Host "`nALL 19 REGRESSION TESTS PASSED!"
}
finally {
    if (Test-Path $testRoot) {
        Remove-Item -Recurse -Force $testRoot -ErrorAction SilentlyContinue
    }
}
