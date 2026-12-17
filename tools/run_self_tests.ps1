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

    Write-Host "`nALL 10 REGRESSION TESTS PASSED!"
}
finally {
    if (Test-Path $testRoot) {
        Remove-Item -Recurse -Force $testRoot -ErrorAction SilentlyContinue
    }
}
