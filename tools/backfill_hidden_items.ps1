param(
    [string]$OpenBetaDataDir = "",
    [string]$TargetRawPath = "",
    [string]$OldBetaPath = "",
    [string]$OutJsonl = "",
    [string]$OutReport = "",
    [switch]$IncludeExtendedCorrespondence
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $scriptDir
$newtonsoftPath = Join-Path $scriptDir "bin\Newtonsoft.Json.dll"
if (-not (Test-Path -LiteralPath $newtonsoftPath)) {
    throw "Missing Newtonsoft.Json.dll at $newtonsoftPath. Run tools\build_tools.ps1 first."
}
Add-Type -Path $newtonsoftPath

if ([string]::IsNullOrWhiteSpace($OpenBetaDataDir)) {
    $OpenBetaDataDir = $env:NRFW_OPEN_BETA_DATA_DIR
}
if ([string]::IsNullOrWhiteSpace($OpenBetaDataDir)) {
    throw "Specify -OpenBetaDataDir '<path-to-open-beta-data>' or set environment variable NRFW_OPEN_BETA_DATA_DIR."
}
if (-not (Test-Path -LiteralPath $OpenBetaDataDir -PathType Container)) {
    throw "OpenBetaDataDir not found: $OpenBetaDataDir"
}

$itemsTsvPath = Join-Path $OpenBetaDataDir "diff\items.tsv"
$corrTsvPath = Join-Path $OpenBetaDataDir "experimental\text\correspondence.tsv"
$encRawPath = Join-Path $OpenBetaDataDir "localization\localized_messages_raw.jsonl"

if (-not (Test-Path -LiteralPath $itemsTsvPath -PathType Leaf)) {
    throw "Required file not found: $itemsTsvPath"
}
if (-not (Test-Path -LiteralPath $corrTsvPath -PathType Leaf)) {
    throw "Required file not found: $corrTsvPath"
}

if ([string]::IsNullOrWhiteSpace($TargetRawPath)) {
    $repoRaw = Join-Path $repoRoot "kb\patches\open_beta\extracted\localized_messages_raw.jsonl"
    if (Test-Path -LiteralPath $repoRaw -PathType Leaf) {
        $TargetRawPath = $repoRaw
    } elseif (Test-Path -LiteralPath $encRawPath -PathType Leaf) {
        $TargetRawPath = $encRawPath
    } else {
        throw "Target localized_messages_raw.jsonl not found. Checked: $repoRaw and $encRawPath"
    }
}
if (-not (Test-Path -LiteralPath $TargetRawPath -PathType Leaf)) {
    throw "TargetRawPath not found: $TargetRawPath"
}

if ([string]::IsNullOrWhiteSpace($OldBetaPath)) {
    $OldBetaPath = Join-Path $repoRoot "kb\old_beta\localized_messages.jsonl"
}
if ([string]::IsNullOrWhiteSpace($OutJsonl)) {
    $OutJsonl = Join-Path $repoRoot "kb\patches\open_beta\overrides\hidden_items_backfill.jsonl"
}
if ([string]::IsNullOrWhiteSpace($OutReport)) {
    $OutReport = Join-Path $repoRoot "kb\patches\open_beta\work\hidden_items_backfill_report.json"
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$hex32Regex = New-Object System.Text.RegularExpressions.Regex('^[0-9a-f]{32}$', [System.Text.RegularExpressions.RegexOptions]::Compiled)
$placeholderFlags = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Compiled
$placeholderExactRegex = New-Object System.Text.RegularExpressions.Regex('^(?:\.{2,}|…+|TBD|TODO|WIP|TEMP|TEST|PLACEHOLDER|N/A|NONE|-+)$', $placeholderFlags)
$placeholderBracketRegex = New-Object System.Text.RegularExpressions.Regex('\[(?:TODO|TBD|WIP|PH|TEMP)\b', $placeholderFlags)
$alphaWordRegex = New-Object System.Text.RegularExpressions.Regex('[A-Za-z]{2,}', [System.Text.RegularExpressions.RegexOptions]::Compiled)
$wsRegex = New-Object System.Text.RegularExpressions.Regex('\s+', [System.Text.RegularExpressions.RegexOptions]::Compiled)

function Read-TsvRecords {
    param([string]$Path)
    $sr = New-Object System.IO.StreamReader($Path, $utf8NoBom, $true)
    try {
        $headerLine = $sr.ReadLine()
        if ($null -eq $headerLine) { return ,@() }
        if ($headerLine.Length -gt 0 -and $headerLine[0] -eq [char]0xFEFF) {
            $headerLine = $headerLine.Substring(1)
        }
        $headers = $headerLine -split "`t"
        $rows = New-Object System.Collections.Generic.List[hashtable]
        while (-not $sr.EndOfStream) {
            $line = $sr.ReadLine()
            if ([string]::IsNullOrEmpty($line)) { continue }
            $cols = $line -split "`t"
            $rec = @{}
            for ($i = 0; $i -lt $headers.Length; $i++) {
                $rec[$headers[$i]] = if ($i -lt $cols.Length) { $cols[$i] } else { "" }
            }
            $rows.Add($rec)
        }
        return ,$rows
    } finally {
        $sr.Dispose()
    }
}

function Load-RawTruthMap {
    param([string]$Path)
    $map = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::Ordinal)
    $sr = New-Object System.IO.StreamReader($Path, $utf8NoBom, $true)
    try {
        while (-not $sr.EndOfStream) {
            $line = $sr.ReadLine()
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $obj = [Newtonsoft.Json.Linq.JObject]::Parse($line)
            $idToken = $obj["id"]
            if ($null -eq $idToken) { continue }
            $id = $idToken.ToString().Trim()
            if ([string]::IsNullOrEmpty($id)) { continue }
            $en = if ($null -ne $obj["en"]) { $obj["en"].ToString() } else { "" }
            $zh = if ($null -ne $obj["zh_cn"]) { $obj["zh_cn"].ToString() } else { "" }
            $tw = if ($null -ne $obj["zh_tw"]) { $obj["zh_tw"].ToString() } else { "" }
            $existing = $null
            if (-not $map.TryGetValue($id, [ref]$existing)) {
                $map[$id] = @{ en = $en; zh_cn = $zh; zh_tw = $tw }
            } else {
                if ([string]::IsNullOrWhiteSpace($existing.en) -and -not [string]::IsNullOrWhiteSpace($en)) {
                    $existing.en = $en
                }
                if ([string]::IsNullOrWhiteSpace($existing.zh_cn) -and -not [string]::IsNullOrWhiteSpace($zh)) {
                    $existing.zh_cn = $zh
                }
                if ([string]::IsNullOrWhiteSpace($existing.zh_tw) -and -not [string]::IsNullOrWhiteSpace($tw)) {
                    $existing.zh_tw = $tw
                }
            }
        }
    } finally {
        $sr.Dispose()
    }
    return ,$map
}

function Get-CandidateCount {
    param([string]$CandidatesJson)
    if ([string]::IsNullOrWhiteSpace($CandidatesJson)) { return 0 }
    try {
        $obj = [Newtonsoft.Json.Linq.JObject]::Parse($CandidatesJson)
        return ($obj.Properties() | Measure-Object).Count
    } catch {
        return 0
    }
}

function Get-SkipPlaceholderReason {
    param([string]$Zh, [string]$En)
    if ([string]::IsNullOrWhiteSpace($Zh)) { return "empty" }
    $t = $Zh.Trim()
    if ($placeholderExactRegex.IsMatch($t)) { return "placeholder" }
    if ($placeholderBracketRegex.IsMatch($t)) { return "placeholder" }
    if (-not [string]::IsNullOrWhiteSpace($En)) {
        $enTrim = $En.Trim()
        if ($t.Equals($enTrim, [System.StringComparison]::Ordinal) -and $alphaWordRegex.IsMatch($t)) {
            return "same_as_en"
        }
    }
    return $null
}

function Increment-Counter {
    param([hashtable]$Counters, [string]$Key)
    if ($Counters.ContainsKey($Key)) {
        $Counters[$Key] = [int]$Counters[$Key] + 1
    } else {
        $Counters[$Key] = 1
    }
}

function Test-RawEmptyAndPresent {
    param(
        [string]$Id,
        [System.Collections.Generic.Dictionary[string,object]]$PrimaryRaw,
        [System.Collections.Generic.Dictionary[string,object]]$CrossCheckRaw
    )
    $row = $null
    if (-not $PrimaryRaw.TryGetValue($Id, [ref]$row)) {
        return "not_in_target_raw"
    }
    if (-not [string]::IsNullOrWhiteSpace($row.zh_cn)) {
        return "already_has_official_zh"
    }
    if (-not [string]::IsNullOrWhiteSpace($row.en)) {
        return "non_empty_en"
    }
    if ($null -ne $CrossCheckRaw) {
        $crow = $null
        if ($CrossCheckRaw.TryGetValue($Id, [ref]$crow)) {
            if (-not [string]::IsNullOrWhiteSpace($crow.zh_cn)) {
                return "already_has_official_zh"
            }
            if (-not [string]::IsNullOrWhiteSpace($crow.en)) {
                return "non_empty_en"
            }
        }
    }
    return $null
}

function Resolve-CanonicalFromOldBeta {
    param(
        [string]$OldKey,
        [string]$TsvZh,
        [System.Collections.Generic.Dictionary[string,object]]$OldBetaMap
    )
    $cleanZh = if ($null -ne $TsvZh) { $TsvZh.Trim() } else { "" }
    $tw = ""
    if ($null -ne $OldBetaMap -and -not [string]::IsNullOrWhiteSpace($OldKey)) {
        $ob = $null
        if ($OldBetaMap.TryGetValue($OldKey, [ref]$ob)) {
            $obZh = if ($null -ne $ob.zh_cn) { $ob.zh_cn.Trim() } else { "" }
            $obTw = if ($null -ne $ob.zh_tw) { $ob.zh_tw.Trim() } else { "" }
            $obEn = if ($null -ne $ob.en) { $ob.en.Trim() } else { "" }
            if (-not [string]::IsNullOrEmpty($obZh)) {
                $normOb = $wsRegex.Replace($obZh, " ").Trim()
                $normTsv = $wsRegex.Replace($cleanZh, " ").Trim()
                if ($normOb.Equals($normTsv, [System.StringComparison]::Ordinal)) {
                    $cleanZh = $obZh
                    $tw = $obTw
                }
            }
            return @{ zh_cn = $cleanZh; zh_tw = $tw; ref_en = $obEn }
        }
    }
    return @{ zh_cn = $cleanZh; zh_tw = $tw; ref_en = "" }
}

# Load inputs (direct file reads only; never recursively scan OpenBetaDataDir)
$primaryRaw = Load-RawTruthMap -Path $TargetRawPath
$crossCheckRaw = $null
if ((Test-Path -LiteralPath $encRawPath -PathType Leaf) -and
    ([System.IO.Path]::GetFullPath($encRawPath) -ne [System.IO.Path]::GetFullPath($TargetRawPath))) {
    $crossCheckRaw = Load-RawTruthMap -Path $encRawPath
}

$itemsRows = Read-TsvRecords -Path $itemsTsvPath
$corrRows = Read-TsvRecords -Path $corrTsvPath

$corrById = New-Object 'System.Collections.Generic.Dictionary[string,hashtable]' ([System.StringComparer]::Ordinal)
foreach ($c in $corrRows) {
    $cid = $c["id"]
    if (-not [string]::IsNullOrWhiteSpace($cid) -and -not $corrById.ContainsKey($cid)) {
        $corrById[$cid] = $c
    }
}

$oldBetaMap = $null
if (-not [string]::IsNullOrWhiteSpace($OldBetaPath) -and (Test-Path -LiteralPath $OldBetaPath -PathType Leaf)) {
    $oldBetaMap = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::Ordinal)
    $sr = New-Object System.IO.StreamReader($OldBetaPath, $utf8NoBom, $true)
    try {
        while (-not $sr.EndOfStream) {
            $line = $sr.ReadLine()
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $obj = [Newtonsoft.Json.Linq.JObject]::Parse($line)
            $oid = if ($null -ne $obj["id"]) { $obj["id"].ToString() } else { "" }
            if ([string]::IsNullOrWhiteSpace($oid)) { continue }
            $ozh = if ($null -ne $obj["zh_cn"]) { $obj["zh_cn"].ToString() } else { "" }
            $otw = if ($null -ne $obj["zh_tw"]) { $obj["zh_tw"].ToString() } else { "" }
            $oen = if ($null -ne $obj["en"]) { $obj["en"].ToString() } else { "" }
            $oldBetaMap[$oid] = @{ zh_cn = $ozh; zh_tw = $otw; en = $oen }
        }
    } finally {
        $sr.Dispose()
    }
}

$emitted = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::Ordinal)
$nameSkips = @{}
$descSkips = @{}
$guidReusedSkipped = New-Object 'System.Collections.Generic.List[hashtable]'
$reusedIdSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
$seenNameKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)

$addedNames = 0
$addedNamesTw = 0
$addedDescs = 0
$addedDescsTw = 0
$addedExtended = 0
$addedExtendedTw = 0

# Pass 1: Item Names from items.tsv (with safe correspondence.tsv fallback)
foreach ($it in $itemsRows) {
    $key = $it["key"]
    if ([string]::IsNullOrEmpty($key) -or -not $hex32Regex.IsMatch($key)) { continue }
    if (-not $seenNameKeys.Add($key)) { continue }

    $rawErr = Test-RawEmptyAndPresent -Id $key -PrimaryRaw $primaryRaw -CrossCheckRaw $crossCheckRaw
    if ($null -ne $rawErr) {
        Increment-Counter -Counters $nameSkips -Key $rawErr
        continue
    }

    $name = $it["name"]
    $oldName = $it["oldName"]
    if (-not [string]::IsNullOrWhiteSpace($oldName) -and
        -not $oldName.Equals($name, [System.StringComparison]::OrdinalIgnoreCase)) {
        Increment-Counter -Counters $nameSkips -Key "guid_reused_renamed"
        [void]$reusedIdSet.Add($key)
        $guidReusedSkipped.Add(@{
            kind = "name"
            id = $key
            item_name = $name
            old_name = $oldName
            old_zh = $it["oldZh"]
        })
        continue
    }

    $corr = $null
    $hasCorr = $corrById.TryGetValue($key, [ref]$corr)
    $oldKey = if ($hasCorr) { $corr["oldKey"] } else { "" }

    $zh = if ($null -ne $it["oldZh"]) { $it["oldZh"].Trim() } else { "" }
    $en = if ($null -ne $it["oldEn"]) { $it["oldEn"].Trim() } else { "" }
    if ([string]::IsNullOrEmpty($zh) -and $hasCorr) {
        $candCount = Get-CandidateCount -CandidatesJson $corr["candidates"]
        if ($corr["hidden"] -eq "1" -and $corr["method"] -eq "asset" -and $candCount -eq 1) {
            $zh = if ($null -ne $corr["oldZh"]) { $corr["oldZh"].Trim() } else { "" }
            $en = if ($null -ne $corr["oldEn"]) { $corr["oldEn"].Trim() } else { "" }
        }
    }

    $phReason = Get-SkipPlaceholderReason -Zh $zh -En $en
    if ($null -ne $phReason) {
        Increment-Counter -Counters $nameSkips -Key $phReason
        continue
    }

    $canon = Resolve-CanonicalFromOldBeta -OldKey $oldKey -TsvZh $zh -OldBetaMap $oldBetaMap
    $emitted[$key] = [ordered]@{
        id = $key
        kind = "name"
        item_name = $name
        old_key = $oldKey
        zh_cn = $canon.zh_cn
        zh_tw = $canon.zh_tw
    }
    $addedNames++
    if (-not [string]::IsNullOrEmpty($canon.zh_tw)) { $addedNamesTw++ }
}

# Pass 2: Item Descriptions from correspondence.tsv (strict single-candidate asset matches only)
$itemsByDesc = New-Object 'System.Collections.Generic.Dictionary[string,System.Collections.Generic.List[hashtable]]' ([System.StringComparer]::Ordinal)
foreach ($it in $itemsRows) {
    $dk = $it["descKey"]
    if ([string]::IsNullOrEmpty($dk) -or -not $hex32Regex.IsMatch($dk)) { continue }
    $list = $null
    if (-not $itemsByDesc.TryGetValue($dk, [ref]$list)) {
        $list = New-Object System.Collections.Generic.List[hashtable]
        $itemsByDesc[$dk] = $list
    }
    $list.Add($it)
}

foreach ($kv in $itemsByDesc.GetEnumerator()) {
    $dk = $kv.Key
    $owningItems = $kv.Value

    $rawErr = Test-RawEmptyAndPresent -Id $dk -PrimaryRaw $primaryRaw -CrossCheckRaw $crossCheckRaw
    if ($null -ne $rawErr) {
        Increment-Counter -Counters $descSkips -Key $rawErr
        continue
    }

    $reusedItem = $null
    foreach ($owner in $owningItems) {
        $on = $owner["oldName"]
        $nm = $owner["name"]
        if (-not [string]::IsNullOrWhiteSpace($on) -and
            -not $on.Equals($nm, [System.StringComparison]::OrdinalIgnoreCase)) {
            $reusedItem = $owner
            break
        }
    }
    if ($null -ne $reusedItem) {
        Increment-Counter -Counters $descSkips -Key "guid_reused_renamed"
        [void]$reusedIdSet.Add($dk)
        $guidReusedSkipped.Add(@{
            kind = "description"
            id = $dk
            item_name = $reusedItem["name"]
            old_name = $reusedItem["oldName"]
        })
        continue
    }

    $corr = $null
    if (-not $corrById.TryGetValue($dk, [ref]$corr)) {
        Increment-Counter -Counters $descSkips -Key "no_correspondence"
        continue
    }
    if ($corr["hidden"] -ne "1") {
        Increment-Counter -Counters $descSkips -Key "not_hidden"
        continue
    }
    if ($corr["method"] -ne "asset") {
        Increment-Counter -Counters $descSkips -Key "non_asset_method"
        continue
    }
    $candCount = Get-CandidateCount -CandidatesJson $corr["candidates"]
    if ($candCount -ne 1) {
        Increment-Counter -Counters $descSkips -Key "multi_or_zero_candidates"
        continue
    }

    $zh = if ($null -ne $corr["oldZh"]) { $corr["oldZh"].Trim() } else { "" }
    $en = if ($null -ne $corr["oldEn"]) { $corr["oldEn"].Trim() } else { "" }
    $phReason = Get-SkipPlaceholderReason -Zh $zh -En $en
    if ($null -ne $phReason) {
        Increment-Counter -Counters $descSkips -Key $phReason
        continue
    }

    if ($emitted.ContainsKey($dk)) {
        Increment-Counter -Counters $descSkips -Key "duplicate_with_name"
        continue
    }

    $oldKey = $corr["oldKey"]
    $canon = Resolve-CanonicalFromOldBeta -OldKey $oldKey -TsvZh $zh -OldBetaMap $oldBetaMap
    $ownerNames = ($owningItems | ForEach-Object { $_["name"] } | Sort-Object -Unique) -join ","
    $emitted[$dk] = [ordered]@{
        id = $dk
        kind = "description"
        item_name = $ownerNames
        old_key = $oldKey
        zh_cn = $canon.zh_cn
        zh_tw = $canon.zh_tw
    }
    $addedDescs++
    if (-not [string]::IsNullOrEmpty($canon.zh_tw)) { $addedDescsTw++ }
}

# Pass 2b: Remaining single-candidate hidden asset entries from correspondence.tsv (e.g. ToolDataAsset not in items.tsv)
foreach ($c in $corrRows) {
    $cid = $c["id"]
    if ([string]::IsNullOrEmpty($cid) -or -not $hex32Regex.IsMatch($cid)) { continue }
    if ($emitted.ContainsKey($cid) -or $reusedIdSet.Contains($cid)) { continue }
    if ($c["hidden"] -ne "1" -or $c["method"] -ne "asset") { continue }
    $candCount = Get-CandidateCount -CandidatesJson $c["candidates"]
    if ($candCount -ne 1) { continue }

    $rawErr = Test-RawEmptyAndPresent -Id $cid -PrimaryRaw $primaryRaw -CrossCheckRaw $crossCheckRaw
    if ($null -ne $rawErr) { continue }

    $zh = if ($null -ne $c["oldZh"]) { $c["oldZh"].Trim() } else { "" }
    $en = if ($null -ne $c["oldEn"]) { $c["oldEn"].Trim() } else { "" }
    $phReason = Get-SkipPlaceholderReason -Zh $zh -En $en
    if ($null -ne $phReason) { continue }

    $oldKey = $c["oldKey"]
    $canon = Resolve-CanonicalFromOldBeta -OldKey $oldKey -TsvZh $zh -OldBetaMap $oldBetaMap
    $kind = if ($oldKey -match '\.Description$') { "description" } else { "name" }
    $rec = [ordered]@{
        id = $cid
        kind = $kind
        item_name = $c["source"]
        old_key = $oldKey
        zh_cn = $canon.zh_cn
        zh_tw = $canon.zh_tw
    }
    $refEn = if (-not [string]::IsNullOrEmpty($canon.ref_en)) { $canon.ref_en } else { $en }
    if (($canon.zh_cn -match '<color=(?!#)' -or $canon.zh_tw -match '<color=(?!#)') -and ($refEn -match '<color=(?!#)')) {
        $rec["ref_en"] = $refEn
    }
    $emitted[$cid] = $rec
    if ($kind -eq "description") {
        $addedDescs++
        if (-not [string]::IsNullOrEmpty($canon.zh_tw)) { $addedDescsTw++ }
    } else {
        $addedNames++
        if (-not [string]::IsNullOrEmpty($canon.zh_tw)) { $addedNamesTw++ }
    }
}

# Pass 3 (opt-in): All remaining single-candidate hidden correspondence entries (dialogues, cinematics, arena, compendium, etc.)
if ($IncludeExtendedCorrespondence) {
    foreach ($c in $corrRows) {
        $cid = $c["id"]
        if ([string]::IsNullOrEmpty($cid) -or -not $hex32Regex.IsMatch($cid)) { continue }
        if ($emitted.ContainsKey($cid) -or $reusedIdSet.Contains($cid)) { continue }
        if ($c["hidden"] -ne "1" -or [string]::IsNullOrWhiteSpace($c["method"])) { continue }
        $candCount = Get-CandidateCount -CandidatesJson $c["candidates"]
        if ($candCount -ne 1) { continue }

        $rawErr = Test-RawEmptyAndPresent -Id $cid -PrimaryRaw $primaryRaw -CrossCheckRaw $crossCheckRaw
        if ($null -ne $rawErr) { continue }

        $zh = if ($null -ne $c["oldZh"]) { $c["oldZh"].Trim() } else { "" }
        $en = if ($null -ne $c["oldEn"]) { $c["oldEn"].Trim() } else { "" }
        $phReason = Get-SkipPlaceholderReason -Zh $zh -En $en
        if ($null -ne $phReason) { continue }

        $oldKey = $c["oldKey"]
        $canon = Resolve-CanonicalFromOldBeta -OldKey $oldKey -TsvZh $zh -OldBetaMap $oldBetaMap
        $rec = [ordered]@{
            id = $cid
            kind = "extended"
            item_name = $c["source"]
            old_key = $oldKey
            zh_cn = $canon.zh_cn
            zh_tw = $canon.zh_tw
        }
        $refEn = if (-not [string]::IsNullOrEmpty($canon.ref_en)) { $canon.ref_en } else { $en }
        if (($canon.zh_cn -match '<color=(?!#)' -or $canon.zh_tw -match '<color=(?!#)') -and ($refEn -match '<color=(?!#)')) {
            $rec["ref_en"] = $refEn
        }
        $emitted[$cid] = $rec
        $addedExtended++
        if (-not [string]::IsNullOrEmpty($canon.zh_tw)) { $addedExtendedTw++ }
    }
}

# Write sorted JSONL output
$outJsonlDir = Split-Path -Parent $OutJsonl
if (-not [string]::IsNullOrEmpty($outJsonlDir)) {
    New-Item -ItemType Directory -Force -Path $outJsonlDir | Out-Null
}
$sortedKeys = New-Object System.Collections.Generic.List[string] ($emitted.Keys)
$sortedKeys.Sort([System.StringComparer]::Ordinal)

$sw = New-Object System.IO.StreamWriter($OutJsonl, $false, $utf8NoBom)
try {
    foreach ($k in $sortedKeys) {
        $lineJson = [Newtonsoft.Json.JsonConvert]::SerializeObject($emitted[$k], [Newtonsoft.Json.Formatting]::None)
        $sw.WriteLine($lineJson)
    }
} finally {
    $sw.Dispose()
}

$nameSkipTotal = 0
foreach ($v in $nameSkips.Values) { $nameSkipTotal += [int]$v }
$descSkipTotal = 0
foreach ($v in $descSkips.Values) { $descSkipTotal += [int]$v }

$orderedNameSkips = [ordered]@{}
foreach ($k in ($nameSkips.Keys | Sort-Object)) { $orderedNameSkips[$k] = $nameSkips[$k] }
$orderedDescSkips = [ordered]@{}
foreach ($k in ($descSkips.Keys | Sort-Object)) { $orderedDescSkips[$k] = $descSkips[$k] }

$reportObj = [ordered]@{
    generated_at_utc = [DateTime]::UtcNow.ToString("o")
    open_beta_data_dir = $OpenBetaDataDir
    target_raw_path = $TargetRawPath
    cross_check_raw_used = ($null -ne $crossCheckRaw)
    old_beta_used = ($null -ne $oldBetaMap)
    out_jsonl = $OutJsonl
    total_emitted = $emitted.Count
    names_added = $addedNames
    names_with_zh_tw = $addedNamesTw
    names_skipped_total = $nameSkipTotal
    names_skipped_reasons = $orderedNameSkips
    descriptions_added = $addedDescs
    descriptions_with_zh_tw = $addedDescsTw
    descriptions_skipped_total = $descSkipTotal
    descriptions_skipped_reasons = $orderedDescSkips
    extended_added = $addedExtended
    extended_with_zh_tw = $addedExtendedTw
    guid_reused_skipped = $guidReusedSkipped
}

$outReportDir = Split-Path -Parent $OutReport
if (-not [string]::IsNullOrEmpty($outReportDir)) {
    New-Item -ItemType Directory -Force -Path $outReportDir | Out-Null
}
[System.IO.File]::WriteAllText(
    $OutReport,
    ($reportObj | ConvertTo-Json -Depth 6),
    $utf8NoBom
)

Write-Host ("Hidden items backfill complete: total={0} (names={1} [zh_tw={2}], descriptions={3} [zh_tw={4}], extended={5} [zh_tw={6}]) | skipped names={7}, descs={8}" -f `
    $emitted.Count, $addedNames, $addedNamesTw, $addedDescs, $addedDescsTw, $addedExtended, $addedExtendedTw, $nameSkipTotal, $descSkipTotal)
Write-Host ("  Name skips: " + (($orderedNameSkips.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ", "))
Write-Host ("  Desc skips: " + (($orderedDescSkips.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ", "))
Write-Host ("  Output JSONL: $OutJsonl")
Write-Host ("  Report JSON : $OutReport")
