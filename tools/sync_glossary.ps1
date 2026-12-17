$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$gDir = Join-Path $root "kb\glossary"
$jsonPath = Join-Path $gDir "glossary.json"

$json = Get-Content $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
$terms = $json.terms

$tsvLines = New-Object System.Collections.Generic.List[string]
$tsvLines.Add("en`tzh_cn`tzh_cn_aliases`ten_variants`tdomain`tstrict`tsource`tnotes")
foreach ($t in $terms) {
    $aliases = ($t.zh_cn_aliases -join ", ")
    $variants = ($t.en_variants -join ", ")
    $strict = if ($t.strict) { "true" } else { "false" }
    $src = if ($t.PSObject.Properties['source'] -and -not [string]::IsNullOrWhiteSpace($t.source)) { $t.source } else { "old_beta_official" }
    $notes = (($t.notes -as [string]) -replace "[\r\n\t]+", " ")
    $tsvLines.Add("$($t.en)`t$($t.zh_cn)`t$aliases`t$variants`t$($t.domain)`t$strict`t$src`t$notes")
}
[System.IO.File]::WriteAllLines((Join-Path $gDir "glossary.tsv"), $tsvLines, (New-Object System.Text.UTF8Encoding($true)))

$md = New-Object System.Text.StringBuilder
[void]$md.AppendLine("# 《恶意不息》官方专有词汇表（共 $($terms.Count) 条）")
[void]$md.AppendLine("")
[void]$md.AppendLine("> 核心词条均核对自 **旧公测** 游戏解包文本（`kb/old_beta/localized_messages.jsonl`），并已预先纳入已确认的 **Open Beta** 新职业系统词条（如 `Insight`→**洞察**、`Traits`→**特质**）。严禁翻译时自行另译。")
[void]$md.AppendLine("> 修改 `glossary.json` 后可运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\sync_glossary.ps1` 一键同步本表与 `glossary.tsv`。")
[void]$md.AppendLine("")

$domainTitles = [ordered]@{
    "class_system" = "Open Beta 职业系统（已确认）"
    "class"        = "职业名称（旧公测官方）"
    "lore"         = "世界观与核心设定"
    "faction"      = "势力与族群"
    "location"     = "地名与区域"
    "npc"          = "主要 NPC 与商人"
    "boss"         = "Boss 与强敌"
    "enemy"        = "敌人分类"
    "weapon_armor" = "武器与护甲类型"
    "item"         = "物品与品质"
    "keyword"      = "词缀与机制关键词"
    "system"       = "系统与玩法"
    "stat"         = "属性与数值"
    "combat"       = "战斗机制"
}

$grouped = @{}
foreach ($grp in ($terms | Group-Object -Property domain)) {
    $grouped[$grp.Name] = $grp.Group
}

$orderedDomains = New-Object System.Collections.Generic.List[string]
foreach ($k in $domainTitles.Keys) {
    if ($grouped.ContainsKey($k)) { $orderedDomains.Add($k) }
}
foreach ($k in ($grouped.Keys | Sort-Object)) {
    if (-not $orderedDomains.Contains($k)) { $orderedDomains.Add($k) }
}

foreach ($d in $orderedDomains) {
    $items = $grouped[$d]
    $title = if ($domainTitles.Contains($d)) { $domainTitles[$d] } else { $d }
    [void]$md.AppendLine("## $title ($($items.Count))")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| 英文 (EN) | 规范简中 (ZH-CN) | 别名/变体 | 严格校验 | 来源 | 备注 |")
    [void]$md.AppendLine("| --- | --- | --- | --- | --- | --- |")
    foreach ($t in $items) {
        $allAlt = @()
        if ($t.en_variants.Count -gt 0) { $allAlt += "EN: " + ($t.en_variants -join ", ") }
        if ($t.zh_cn_aliases.Count -gt 0) { $allAlt += "ZH: " + ($t.zh_cn_aliases -join ", ") }
        $altStr = ($allAlt -join "; ")
        $strictStr = if ($t.strict) { "是" } else { "否" }
        $src = if ($t.PSObject.Properties['source'] -and -not [string]::IsNullOrWhiteSpace($t.source)) { $t.source } else { "old_beta" }
        [void]$md.AppendLine("| $($t.en) | **$($t.zh_cn)** | $altStr | $strictStr | $src | $($t.notes) |")
    }
    [void]$md.AppendLine("")
}

[System.IO.File]::WriteAllText((Join-Path $gDir "glossary.md"), $md.ToString(), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Synced $($terms.Count) terms -> glossary.tsv & glossary.md"
