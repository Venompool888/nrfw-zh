param(
    [string]$Version = "",
    [string]$PrevDllCompatibleVersion = "",
    [string]$ReleaseNotesPath = "",
    [string]$OutputDir = "",
    [string]$BrowserExe = ""
)

$ErrorActionPreference = "Stop"

$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $toolsDir
$distDir = Join-Path $repoRoot "mod\dist"
$manualAssetsDir = Join-Path $repoRoot "mod\assets\quark_manual"

if (-not $Version) {
    $patchCpp = Join-Path $repoRoot "mod\native_proxy\nrfw_patch.cpp"
    if (-not (Test-Path $patchCpp)) {
        throw "Missing $patchCpp; pass -Version explicitly."
    }
    $cppText = [System.IO.File]::ReadAllText($patchCpp, [System.Text.Encoding]::UTF8)
    $m = [regex]::Match($cppText, 'kProxyVersion\s*=\s*"([^"]+)"')
    if (-not $m.Success) {
        throw "Could not parse kProxyVersion from $patchCpp"
    }
    $Version = $m.Groups[1].Value -replace '-standalone$', ''
}
$Version = $Version.Trim()
if ($Version -notmatch '^v') {
    $Version = "v$Version"
}

if ($PrevDllCompatibleVersion) {
    $PrevDllCompatibleVersion = $PrevDllCompatibleVersion.Trim()
    if ($PrevDllCompatibleVersion -notmatch '^v') {
        $PrevDllCompatibleVersion = "v$PrevDllCompatibleVersion"
    }
}

if (-not $ReleaseNotesPath) {
    $ReleaseNotesPath = Join-Path $distDir "RELEASE_NOTES_${Version}.md"
}
if (-not $OutputDir) {
    $OutputDir = Join-Path $distDir "quark_stage_${Version}"
}

if (-not $BrowserExe) {
    $candidates = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
    )
    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path $cand)) {
            $BrowserExe = $cand
            break
        }
    }
}
if (-not $BrowserExe -or -not (Test-Path $BrowserExe)) {
    throw "Could not find Chrome or Edge for headless PDF rendering. Pass -BrowserExe."
}

$bundleDir = Join-Path $distDir "NRFW_OpenBeta_ZH_${Version}_Standalone"
$zipSrc = Join-Path $distDir "NRFW_OpenBeta_ZH_${Version}_Standalone.zip"
$img4kSrc = Join-Path $bundleDir "NRFW_OpenBeta_ZH_${Version}_Guide_4K.png"
$exampleSrc = Join-Path $bundleDir "示例图.png"
$pdfSrc = Join-Path $bundleDir "NRFW_OpenBeta_ZH_${Version}_Guide.pdf"
$dllSrc = Join-Path $bundleDir "version.dll"
$jsonSrc = Join-Path $bundleDir "runtime_patch_delta.json"

$fontReg = Join-Path $repoRoot "kb\old_beta\fonts\NotoSerifSC-Regular.otf"
$fontBold = Join-Path $repoRoot "kb\old_beta\fonts\NotoSerifSC-Bold.otf"
$fontArcon = Join-Path $manualAssetsDir "Arcon-Regular.otf"
$logoPath = Join-Path $manualAssetsDir "nrftw_logo.png"
$loadingBgPath = Join-Path $manualAssetsDir "loading_bg.jpg"
$sacramentBgPath = Join-Path $manualAssetsDir "sacrament_bg.jpg"
$goldDiamondPath = Join-Path $manualAssetsDir "gold_diamond.jpg"
$dividerPath = Join-Path $manualAssetsDir "divider.png"
$ornamentTlPath = Join-Path $manualAssetsDir "ornament_tl.png"
$manualTplPath = Join-Path $manualAssetsDir "manual_template.html"
$quickTplPath = Join-Path $manualAssetsDir "quick_upgrade_template.html"
$changelogTplPath = Join-Path $manualAssetsDir "changelog_template.html"
$warningSrc = Join-Path $manualAssetsDir "[极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png"

foreach ($req in @(
    $zipSrc, $img4kSrc, $exampleSrc, $warningSrc, $pdfSrc, $dllSrc, $jsonSrc, $ReleaseNotesPath,
    $fontReg, $fontBold, $fontArcon, $logoPath, $loadingBgPath, $sacramentBgPath,
    $goldDiamondPath, $dividerPath, $ornamentTlPath, $manualTplPath, $quickTplPath, $changelogTplPath
)) {
    if (-not (Test-Path -LiteralPath $req -PathType Leaf)) {
        throw "Missing required release asset/template: $req"
    }
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Format-InlineHtml([string]$raw) {
    $enc = [System.Net.WebUtility]::HtmlEncode($raw)
    $enc = [regex]::Replace($enc, '\*\*([^*]+)\*\*', '<strong>$1</strong>')
    $enc = [regex]::Replace($enc, '`([^`]+)`', '<span class="mono">$1</span>')
    return $enc
}

function Extract-HighlightsHtml([string]$mdPath) {
    $raw = [System.IO.File]::ReadAllText($mdPath, $utf8NoBom)
    $lines = $raw -split "\r?\n"
    $items = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        $trim = $line.Trim()
        if ($trim -match '^>\s*(.+)$') {
            $items.Add("<li>" + (Format-InlineHtml $Matches[1]) + "</li>")
        }
        elseif ($trim -match '^###\s+(.+)$') {
            $items.Add("<li><strong>" + (Format-InlineHtml $Matches[1]) + "</strong></li>")
        }
        if ($items.Count -ge 4) { break }
    }
    if ($items.Count -eq 0) {
        $items.Add("<li>包含最新游戏文本修正、视觉高亮与稳定性优化，详见更新日志 PDF。</li>")
    }
    return ($items -join "`n")
}

function Convert-ReleaseNotesToHtml([string]$mdPath) {
    $raw = [System.IO.File]::ReadAllText($mdPath, $utf8NoBom)
    $lines = $raw -split "\r?\n"

    $quoteHtml = ""
    $sections = New-Object System.Collections.Generic.List[string]
    $state = @{
        inSection = $false
        inList    = $false
        inTable   = $false
    }
    $sb = New-Object System.Text.StringBuilder

    $closeList = {
        if ($state.inList) {
            [void]$sb.AppendLine("</ul>")
            $state.inList = $false
        }
    }
    $closeTable = {
        if ($state.inTable) {
            [void]$sb.AppendLine("</tbody></table>")
            $state.inTable = $false
        }
    }
    $closeSection = {
        & $closeList
        & $closeTable
        if ($state.inSection) {
            [void]$sb.AppendLine("</section>")
            $sections.Add($sb.ToString())
            [void]$sb.Clear()
            $state.inSection = $false
        }
    }

    $seenH1 = $false
    foreach ($line in $lines) {
        $trim = $line.Trim()
        if (-not $seenH1 -and $trim -match '^#\s+') {
            $seenH1 = $true
            continue
        }
        if (-not $state.inSection -and $trim -match '^>\s*(.+)$') {
            $quoteHtml = '<div class="hero-quote">' + (Format-InlineHtml $Matches[1]) + '</div>'
            continue
        }
        if ($trim -match '^##\s+(.+)$') {
            & $closeSection
            $state.inSection = $true
            [void]$sb.AppendLine('<section class="sec-card">')
            [void]$sb.AppendLine('<h2 class="sec-h2">' + (Format-InlineHtml $Matches[1]) + '</h2>')
            continue
        }
        if (-not $trim) {
            & $closeList
            & $closeTable
            continue
        }
        if (-not $state.inSection) {
            $state.inSection = $true
            [void]$sb.AppendLine('<section class="sec-card">')
        }
        if ($trim -match '^###\s+(.+)$') {
            & $closeList
            & $closeTable
            [void]$sb.AppendLine('<h3 class="sec-h3">' + (Format-InlineHtml $Matches[1]) + '</h3>')
            continue
        }
        if ($trim -match '^\|[\s:|-]+\|$') {
            continue
        }
        if ($trim -match '^\|(.+)\|$') {
            & $closeList
            $cells = ($Matches[1] -split '\|') | ForEach-Object { $_.Trim() }
            if (-not $state.inTable) {
                $state.inTable = $true
                [void]$sb.AppendLine('<table class="log-table"><thead><tr>')
                foreach ($c in $cells) {
                    [void]$sb.Append('<th>' + (Format-InlineHtml $c) + '</th>')
                }
                [void]$sb.AppendLine('</tr></thead><tbody>')
            }
            else {
                [void]$sb.Append('<tr>')
                foreach ($c in $cells) {
                    [void]$sb.Append('<td>' + (Format-InlineHtml $c) + '</td>')
                }
                [void]$sb.AppendLine('</tr>')
            }
            continue
        }
        if ($line -match '^\s{2,}[-*]\s+(.+)$') {
            & $closeTable
            if (-not $state.inList) {
                $state.inList = $true
                [void]$sb.AppendLine('<ul class="sec-ul">')
            }
            [void]$sb.AppendLine('<li class="nested">' + (Format-InlineHtml $Matches[1]) + '</li>')
            continue
        }
        if ($trim -match '^[-*]\s+(.+)$') {
            & $closeTable
            if (-not $state.inList) {
                $state.inList = $true
                [void]$sb.AppendLine('<ul class="sec-ul">')
            }
            [void]$sb.AppendLine('<li>' + (Format-InlineHtml $Matches[1]) + '</li>')
            continue
        }
        & $closeList
        & $closeTable
        [void]$sb.AppendLine('<p class="sec-p">' + (Format-InlineHtml $trim) + '</p>')
    }
    & $closeSection

    $body = ($sections -join "`n")
    if ([string]::IsNullOrWhiteSpace($body)) {
        throw "Parsed changelog body HTML was unexpectedly empty for $mdPath"
    }
    return @{
        QuoteHtml = $quoteHtml
        BodyHtml  = $body
    }
}

if (Test-Path $OutputDir) {
    Remove-Item -Recurse -Force $OutputDir
}

$mainFolderName = "点我下载_当前最新_${Version}"
$guideFolderName = "01_不会装点这里看图（4K图文教程+PDF+示例图）"
$quickFolderName = "02_老玩家升级专用（免解压直接覆盖）"
$zipFileName = "NRFW_OpenBeta_ZH_${Version}_Standalone.zip"
$topManualName = "【第一步先点我】${Version}_傻瓜式安装说明书.pdf"
$changelogFileName = "04_${Version}_详细更新日志.pdf"
$quickPdfName = "00_老玩家看我_升级说明.pdf"

$mainDir = Join-Path $OutputDir $mainFolderName
$guideDir = Join-Path $mainDir $guideFolderName
$quickDir = Join-Path $mainDir $quickFolderName
New-Item -ItemType Directory -Force -Path $OutputDir, $mainDir, $guideDir, $quickDir | Out-Null

Copy-Item -Force $zipSrc (Join-Path $mainDir $zipFileName)
Copy-Item -Force $zipSrc (Join-Path $guideDir $zipFileName)
Copy-Item -Force $img4kSrc (Join-Path $guideDir "01_一图看懂安装_4K高清.png")
Copy-Item -Force $exampleSrc (Join-Path $guideDir "02_游戏根目录放完长这样_示例图.png")
# Keep the brackets in the fixed Quark warning filename literal.
Copy-Item -LiteralPath $warningSrc -Destination $guideDir -Force
Copy-Item -Force $pdfSrc (Join-Path $guideDir "03_完整图文安装说明书.pdf")
Copy-Item -Force $jsonSrc (Join-Path $quickDir "runtime_patch_delta.json")
Copy-Item -Force $dllSrc (Join-Path $quickDir "version.dll")

$zipItem = Get-Item (Join-Path $mainDir $zipFileName)
$dllItem = Get-Item (Join-Path $quickDir "version.dll")
$jsonItem = Get-Item (Join-Path $quickDir "runtime_patch_delta.json")
$zipHash = (Get-FileHash -Path $zipItem.FullName -Algorithm SHA256).Hash
$dllHash = (Get-FileHash -Path $dllItem.FullName -Algorithm SHA256).Hash
$jsonHash = (Get-FileHash -Path $jsonItem.FullName -Algorithm SHA256).Hash

if ($PrevDllCompatibleVersion) {
    $upgradeStepHtml = @"
若你之前已装过 <span class="gold-em">${PrevDllCompatibleVersion}</span>：<br />
只需要下载里面的 <span class="mono">runtime_patch_delta.json</span> 覆盖原文件即可（不用重下 <span class="mono">version.dll</span>，甚至支持开着游戏覆盖后按 <span class="mono">F9</span> 立刻生效）。<br />
若从更早版本升级，请同时覆盖 <span class="mono">version.dll</span> 与 <span class="mono">runtime_patch_delta.json</span>。
"@
    $quickUpgradeHtml = @"
<div class="option-box best">
  <span class="tag tag-sage">推荐 · ${PrevDllCompatibleVersion} 玩家直接覆盖 1 个文件</span><br />
  如果你之前已经安装过 <strong>${PrevDllCompatibleVersion}</strong>：只需下载本文件夹内的 <span class="mono">runtime_patch_delta.json</span> 直接覆盖游戏根目录原文件即可！<br />
  本版 <span class="mono">${Version}</span> 的 <span class="mono">version.dll</span> 与 <span class="mono">${PrevDllCompatibleVersion}</span> 完全一致，无需重新下载。
</div>
<div class="option-box">
  <span class="tag tag-gold">更早版本 / 不确定旧版本号</span><br />
  如果你是从更早版本升级，或者不确定以前装的是哪一版，请同时下载本文件夹内的 <span class="mono">version.dll</span> 和 <span class="mono">runtime_patch_delta.json</span> 一起覆盖到游戏根目录。
</div>
"@
}
else {
    $upgradeStepHtml = @"
直接下载里面的 <span class="mono">version.dll</span> 和 <span class="mono">runtime_patch_delta.json</span> 两个核心文件，覆盖到游戏根目录即可，无需下载与解压完整压缩包。
"@
    $quickUpgradeHtml = @"
<div class="option-box best">
  <span class="tag tag-gold">老玩家免解压覆盖</span><br />
  请同时下载本文件夹内的 <span class="mono">version.dll</span> 和 <span class="mono">runtime_patch_delta.json</span>，直接覆盖到游戏根目录即可完成升级，无需下载和解压完整压缩包。
</div>
"@
}

$highlightsHtml = Extract-HighlightsHtml $ReleaseNotesPath
$parsedNotes = Convert-ReleaseNotesToHtml $ReleaseNotesPath

$sharedTokens = @{
    "{{VERSION}}"          = $Version
    "{{FONT_REG_URI}}"     = ([System.Uri]$fontReg).AbsoluteUri
    "{{FONT_BOLD_URI}}"    = ([System.Uri]$fontBold).AbsoluteUri
    "{{FONT_ARCON_URI}}"   = ([System.Uri]$fontArcon).AbsoluteUri
    "{{LOGO_URI}}"         = ([System.Uri]$logoPath).AbsoluteUri
    "{{LOADING_BG_URI}}"   = ([System.Uri]$loadingBgPath).AbsoluteUri
    "{{SACRAMENT_BG_URI}}" = ([System.Uri]$sacramentBgPath).AbsoluteUri
    "{{GOLD_DIAMOND_URI}}" = ([System.Uri]$goldDiamondPath).AbsoluteUri
    "{{DIVIDER_URI}}"      = ([System.Uri]$dividerPath).AbsoluteUri
    "{{ORNAMENT_TL_URI}}"  = ([System.Uri]$ornamentTlPath).AbsoluteUri
    "{{EXAMPLE_IMG_URI}}"  = ([System.Uri]$exampleSrc).AbsoluteUri
    "{{MAIN_FOLDER_NAME}}" = [System.Net.WebUtility]::HtmlEncode($mainFolderName)
    "{{GUIDE_FOLDER_NAME}}"= [System.Net.WebUtility]::HtmlEncode($guideFolderName)
    "{{QUICK_FOLDER_NAME}}"= [System.Net.WebUtility]::HtmlEncode($quickFolderName)
    "{{ZIP_FILE_NAME}}"    = [System.Net.WebUtility]::HtmlEncode($zipFileName)
    "{{CHANGELOG_FILE_NAME}}" = [System.Net.WebUtility]::HtmlEncode($changelogFileName)
    "{{ZIP_SIZE}}"         = [string]$zipItem.Length
    "{{ZIP_SHA256}}"       = $zipHash
    "{{DLL_SIZE}}"         = [string]$dllItem.Length
    "{{DLL_SHA256}}"       = $dllHash
    "{{JSON_SIZE}}"        = [string]$jsonItem.Length
    "{{JSON_SHA256}}"      = $jsonHash
    "{{UPGRADE_STEP_HTML}}"= $upgradeStepHtml
    "{{QUICK_UPGRADE_HTML}}" = $quickUpgradeHtml
    "{{HIGHLIGHTS_HTML}}"  = $highlightsHtml
    "{{CHANGELOG_QUOTE_HTML}}" = $parsedNotes.QuoteHtml
    "{{CHANGELOG_BODY_HTML}}"  = $parsedNotes.BodyHtml
}

function Render-TemplateToPdf([string]$tplPath, [string]$tempHtmlPath, [string]$pdfOutPath, [string]$profileDir) {
    $html = [System.IO.File]::ReadAllText($tplPath, $utf8NoBom)
    foreach ($kv in $sharedTokens.GetEnumerator()) {
        $html = $html.Replace($kv.Key, $kv.Value)
    }
    [System.IO.File]::WriteAllText($tempHtmlPath, $html, $utf8NoBom)
    $uri = ([System.Uri]$tempHtmlPath).AbsoluteUri
    $pdfArgs = @(
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--user-data-dir=$profileDir",
        "--no-pdf-header-footer",
        "--print-to-pdf=$pdfOutPath",
        $uri
    )
    $p = Start-Process -FilePath $BrowserExe -ArgumentList $pdfArgs -Wait -PassThru -NoNewWindow
    if ($p.ExitCode -ne 0 -or -not (Test-Path $pdfOutPath) -or (Get-Item $pdfOutPath).Length -le 0) {
        throw "Failed rendering PDF $pdfOutPath (exit=$($p.ExitCode))"
    }
}

$tempRoot = Join-Path $env:TEMP ("nrfw_quark_pdf_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
$profileDir = Join-Path $tempRoot "browser_profile"
New-Item -ItemType Directory -Force -Path $tempRoot, $profileDir | Out-Null

try {
    Render-TemplateToPdf $manualTplPath (Join-Path $tempRoot "manual.html") (Join-Path $OutputDir $topManualName) $profileDir
    Render-TemplateToPdf $quickTplPath (Join-Path $tempRoot "quick.html") (Join-Path $quickDir $quickPdfName) $profileDir
    Render-TemplateToPdf $changelogTplPath (Join-Path $tempRoot "changelog.html") (Join-Path $guideDir $changelogFileName) $profileDir
}
finally {
    if (Test-Path $tempRoot) {
        Remove-Item -Recurse -Force $tempRoot -ErrorAction SilentlyContinue
    }
}

Write-Output "STAGED_OK: $OutputDir (Version=$Version)"
Get-ChildItem -Path $OutputDir -Recurse | Select-Object FullName, Length | Format-Table -AutoSize
Write-Output ("ZIP_SHA256={0}" -f $zipHash)
Write-Output ("DLL_SHA256={0}" -f $dllHash)
Write-Output ("JSON_SHA256={0}" -f $jsonHash)
