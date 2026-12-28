param(
    [string]$Version = "",
    [string]$BrowserExe = "",
    [string]$PatchJsonPath = ""
)

$ErrorActionPreference = "Stop"

$modDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $modDir
$assetsDir = Join-Path $modDir "assets"
$distDir = Join-Path $modDir "dist"
$stagingDir = Join-Path $distDir "NRFW_OpenBeta_ZH_Standalone"

if (-not $Version) {
    $patchCpp = Join-Path $modDir "native_proxy\nrfw_patch.cpp"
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
    throw "Could not find Chrome or Edge for headless guide rendering. Pass -BrowserExe."
}

$dllSrc = Join-Path $stagingDir "version.dll"
$jsonSrc = if ($PatchJsonPath) { $PatchJsonPath } else { Join-Path $stagingDir "runtime_patch_delta.json" }
$exampleSrc = Join-Path $assetsDir "示例图.png"
$warningPngName = "[极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png"
$warningSrc = Join-Path $assetsDir "quark_manual\$warningPngName"
$playerToolsDir = Join-Path $assetsDir "player_tools"
$sdTxtName = "SteamDeck启动选项_点开复制.txt"
$sdTxtSrc = Join-Path $playerToolsDir $sdTxtName
$vertBg = Join-Path $assetsDir "guide_vertical_bg.jpg"
$bg4k = Join-Path $assetsDir "guide_4k_bg.jpg"
$vertTpl = Join-Path $assetsDir "guide_vertical_template.html"
$tpl4k = Join-Path $assetsDir "guide_4k_template.html"
$fontReg = Join-Path $repoRoot "kb\old_beta\fonts\NotoSerifSC-Regular.otf"
$fontBold = Join-Path $repoRoot "kb\old_beta\fonts\NotoSerifSC-Bold.otf"

foreach ($req in @($dllSrc, $jsonSrc, $exampleSrc, $warningSrc, $sdTxtSrc, $vertBg, $bg4k, $vertTpl, $tpl4k, $fontReg, $fontBold)) {
    if (-not (Test-Path -LiteralPath $req -PathType Leaf)) {
        throw "Missing required asset/artifact: $req"
    }
}

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$readmeText = @"
《恶意不息 (No Rest for the Wicked)》Open Beta 简繁双语汉化优化补丁 $Version
免 MelonLoader / 免联网 / 零运行库依赖，1 秒安装与卸载（同一补丁包同时支持简体中文与繁体中文）

【极度易错提醒 · 必看】
1. 仅适用于 64 位 Steam「Open Beta 职业公测版」（本包对应 BuildID 37081），请勿放进旧版抢先体验（EA）客户端目录！
2. 切勿把文件放进 NoRestForTheWicked_Data 子目录里面！必须放在能看到 NoRestForTheWicked.exe 的游戏根目录（详见包内「示例图.png」与「[极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png」）。
3. 夸克网盘请每次直接打开永久分享链接下载最新版，切勿从自己网盘旧的「转存目录」下载；若浏览器重复下载产生 version (1).dll 或 runtime_patch_delta (1).json，务必去掉 (1) 后缀再覆盖。

安装步骤（仅需复制 2 个文件，10 秒完成）：
1. 下载并解压 NRFW_OpenBeta_ZH_${Version}_Standalone.zip。
2. 在 Steam 中右键游戏 《恶意不息》 -> 管理 -> 浏览本地文件，打开能看到 NoRestForTheWicked.exe 的游戏根目录。
3. 把解压出来的 version.dll 和 runtime_patch_delta.json 两个文件复制进这个根目录即可（若提示同名选「替换目标中的文件」，切勿重命名，切勿放进 NoRestForTheWicked_Data）。
4. 从 Steam 正常启动游戏：在游戏设置中选择「简体中文」或「繁體中文」，补丁均会自动匹配并加载对应的精校译文；切回英文等其他语言时也会自动还原。

如何确认补丁已成功生效？
- 进入游戏主菜单后，留意屏幕版本号旁出现「汉化优化 $Version」（繁体模式为「漢化優化 $Version」）角标，即可确认补丁已加载。若看不到角标，可查看游戏根目录 nrfw_zh_patch.log，搜索「汉化补丁状态」并核对 Data=$Version 和 BuildID=37081。

默认自动启用（已取消 F8 / F9 热键占用）：
- 自 v0.3.6 起取消 F8 / F9 快捷键占位，彻底避免与游戏按键或其他 Mod 冲突；装好后选择「简体中文」或「繁體中文」即默认自动生效。
- 在游戏设置中切换「简体中文 ↔ 繁體中文 ↔ 英文」时，译文与主菜单角标均会实时切换或自动还原；后续更新补丁时退出游戏覆盖文件重启即可。

卸载 / 清理旧版 MelonLoader 残留：
- 卸载本补丁：退出游戏后，删除游戏根目录下的 version.dll、runtime_patch_delta.json（以及运行后生成的 nrfw_zh_patch.log）即可 100% 恢复官方原版，不留任何残留。
- 清理以前装过的旧版 MelonLoader 残留：退出游戏后，可安全删除游戏根目录下的 MelonLoader/、Mods/、Plugins/、UserLibs/、UserData/、dobby.dll 与旧版 version.dll（绝不影响游戏存档，存档位于 %USERPROFILE%\AppData\LocalLow\Moon Studios\NoRestForTheWicked）。

Steam Deck / Linux (Proton) 安装方式：
1. 切换到桌面模式，将 version.dll 与 runtime_patch_delta.json 复制进游戏根目录（NoRestForTheWicked.exe 同级）。
2. 打开包内的「SteamDeck启动选项_点开复制.txt」，直接复制第一行：
   WINEDLLOVERRIDES="version=n,b" %command%
   粘贴到 Steam 游戏 -> 属性 -> 通用 -> 启动选项（注意英文双引号，免手打出错），装完后可切回游戏模式。
3. 卸载时删掉上述两个文件并清空启动选项即可。

与 MelonLoader / 玩法 Mod 共存：
- 只用汉化：照旧把 version.dll + runtime_patch_delta.json 放进游戏根目录，免 MelonLoader、零依赖。
- 汉化 + Mod 同开：直接安装 MelonLoader 0.7.x（默认使用 winmm.dll）并把 Mod 放进 Mods/，无需卸载或替换汉化补丁，二者自动共存。
- 提醒：切勿使用旧版或手动改名为 version.dll 的 MelonLoader（会直接覆盖汉化补丁），也不要在 Mods/ 中残留旧版 NRFWChinesePatch.dll。

与其他 version.dll Mod / 修改器加载器共存（version_chain.dll）：
- 如果你同时需要使用另一个依赖 version.dll 的第三方 Mod 或加载器，只需把对方提供的 version.dll 改名为 version_chain.dll 放在游戏根目录（与本补丁的 version.dll 同级），本补丁会在后台线程自动链式加载 version_chain.dll。

注意事项：
- 不要重命名本补丁的 version.dll；部分杀软或 Windows Defender 可能会拦截未签名的 DLL，若进游戏主菜单未出现「汉化优化」角标，请检查游戏根目录是否放对位置以及安全中心隔离区并添加到信任白名单（也可查看根目录生成的 nrfw_zh_patch.log 中文诊断信息）。
"@

$stagingReadme = Join-Path $stagingDir "使用说明.txt"
[System.IO.File]::WriteAllText($stagingReadme, $readmeText, $utf8Bom)

$verBundleDir = Join-Path $distDir "NRFW_OpenBeta_ZH_${Version}_Standalone"
$verZipPath = Join-Path $distDir "NRFW_OpenBeta_ZH_${Version}_Standalone.zip"
if (Test-Path -LiteralPath $verBundleDir) { Remove-Item -LiteralPath $verBundleDir -Recurse -Force }
if (Test-Path -LiteralPath $verZipPath) { Remove-Item -LiteralPath $verZipPath -Force }
New-Item -ItemType Directory -Force -Path $verBundleDir | Out-Null

Copy-Item -LiteralPath $dllSrc -Destination (Join-Path $verBundleDir "version.dll") -Force
Copy-Item -LiteralPath $jsonSrc -Destination (Join-Path $verBundleDir "runtime_patch_delta.json") -Force
Copy-Item -LiteralPath $stagingReadme -Destination (Join-Path $verBundleDir "使用说明.txt") -Force
Copy-Item -LiteralPath $exampleSrc -Destination (Join-Path $verBundleDir "示例图.png") -Force
Copy-Item -LiteralPath $warningSrc -Destination (Join-Path $verBundleDir $warningPngName) -Force
Copy-Item -LiteralPath $sdTxtSrc -Destination (Join-Path $verBundleDir $sdTxtName) -Force

$pdfOut = Join-Path $verBundleDir "NRFW_OpenBeta_ZH_${Version}_Guide.pdf"
$png4kOut = Join-Path $verBundleDir "NRFW_OpenBeta_ZH_${Version}_Guide_4K.png"

$fontRegUri = ([System.Uri]$fontReg).AbsoluteUri
$fontBoldUri = ([System.Uri]$fontBold).AbsoluteUri
$vertBgUri = ([System.Uri]$vertBg).AbsoluteUri
$bg4kUri = ([System.Uri]$bg4k).AbsoluteUri

$tempRoot = Join-Path $env:TEMP ("nrfw_pkg_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
$profileDir = Join-Path $tempRoot "browser_profile"
New-Item -ItemType Directory -Force -Path $tempRoot, $profileDir | Out-Null

try {
    $vertHtmlPath = Join-Path $tempRoot "guide_vertical.html"
    $vertHtml = [System.IO.File]::ReadAllText($vertTpl, $utf8NoBom)
    $vertHtml = $vertHtml.Replace("{{VERSION}}", $Version).Replace("{{BG_URI}}", $vertBgUri).Replace("{{FONT_REG_URI}}", $fontRegUri).Replace("{{FONT_BOLD_URI}}", $fontBoldUri)
    [System.IO.File]::WriteAllText($vertHtmlPath, $vertHtml, $utf8NoBom)
    $vertHtmlUri = ([System.Uri]$vertHtmlPath).AbsoluteUri

    $html4kPath = Join-Path $tempRoot "guide_4k.html"
    $html4k = [System.IO.File]::ReadAllText($tpl4k, $utf8NoBom)
    $html4k = $html4k.Replace("{{VERSION}}", $Version).Replace("{{BG_URI}}", $bg4kUri).Replace("{{FONT_REG_URI}}", $fontRegUri).Replace("{{FONT_BOLD_URI}}", $fontBoldUri)
    [System.IO.File]::WriteAllText($html4kPath, $html4k, $utf8NoBom)
    $html4kUri = ([System.Uri]$html4kPath).AbsoluteUri

    $pdfArgs = @(
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--user-data-dir=$profileDir",
        "--no-pdf-header-footer",
        "--print-to-pdf=$pdfOut",
        $vertHtmlUri
    )
    $pPdf = Start-Process -FilePath $BrowserExe -ArgumentList $pdfArgs -Wait -PassThru -NoNewWindow
    if ($pPdf.ExitCode -ne 0 -or -not (Test-Path $pdfOut) -or (Get-Item $pdfOut).Length -le 0) {
        throw "Failed rendering Guide PDF at $pdfOut (exit=$($pPdf.ExitCode))"
    }

    $pngArgs = @(
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--user-data-dir=$profileDir",
        "--hide-scrollbars",
        "--window-size=3840,2160",
        "--force-device-scale-factor=1",
        "--screenshot=$png4kOut",
        $html4kUri
    )
    $pPng = Start-Process -FilePath $BrowserExe -ArgumentList $pngArgs -Wait -PassThru -NoNewWindow
    if ($pPng.ExitCode -ne 0 -or -not (Test-Path $png4kOut) -or (Get-Item $png4kOut).Length -le 0) {
        throw "Failed rendering Guide 4K PNG at $png4kOut (exit=$($pPng.ExitCode))"
    }
}
finally {
    if (Test-Path $tempRoot) {
        Remove-Item -Recurse -Force $tempRoot -ErrorAction SilentlyContinue
    }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $verBundleDir,
    $verZipPath,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false
)

Write-Output ("Packaged OK: {0}" -f $verBundleDir)
$newtonsoftDll = Join-Path $repoRoot "tools\bin\Newtonsoft.Json.dll"
if (Test-Path -LiteralPath $newtonsoftDll) {
    Add-Type -Path $newtonsoftDll
    function Get-PkgJsonObjectPropertyCount {
        param([Newtonsoft.Json.Linq.JObject]$Obj, [string]$PropName)
        if ($null -eq $Obj) { return 0 }
        $child = $Obj[$PropName] -as [Newtonsoft.Json.Linq.JObject]
        if ($null -eq $child) { return 0 }
        return ($child.Properties() | Measure-Object | Select-Object -ExpandProperty Count)
    }
    $pkgPatchObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText((Join-Path $verBundleDir "runtime_patch_delta.json"), $utf8NoBom))
    $pkgTwObj = $pkgPatchObj["zh_tw"] -as [Newtonsoft.Json.Linq.JObject]
    Write-Output ("Patch Counts [zh_cn]: by_id={0}, text_assets={1}, by_ui_text={2}, by_ui_named_text={3}" -f `
        (Get-PkgJsonObjectPropertyCount $pkgPatchObj "by_id"), `
        (Get-PkgJsonObjectPropertyCount $pkgPatchObj "text_assets"), `
        (Get-PkgJsonObjectPropertyCount $pkgPatchObj "by_ui_text"), `
        (Get-PkgJsonObjectPropertyCount $pkgPatchObj "by_ui_named_text"))
    Write-Output ("Patch Counts [zh_tw]: by_id={0}, text_assets={1}, by_ui_text={2}, by_ui_named_text={3}" -f `
        (Get-PkgJsonObjectPropertyCount $pkgTwObj "by_id"), `
        (Get-PkgJsonObjectPropertyCount $pkgTwObj "text_assets"), `
        (Get-PkgJsonObjectPropertyCount $pkgTwObj "by_ui_text"), `
        (Get-PkgJsonObjectPropertyCount $pkgTwObj "by_ui_named_text"))
}
foreach ($item in (Get-ChildItem -LiteralPath $verBundleDir | Sort-Object Name)) {
    Write-Output ("  - {0} ({1} bytes)" -f $item.Name, $item.Length)
}
$zipInfo = Get-Item -LiteralPath $verZipPath
$zipHash = (Get-FileHash -LiteralPath $verZipPath -Algorithm SHA256).Hash
$dllHash = (Get-FileHash -LiteralPath (Join-Path $verBundleDir "version.dll") -Algorithm SHA256).Hash
$jsonHash = (Get-FileHash -LiteralPath (Join-Path $verBundleDir "runtime_patch_delta.json") -Algorithm SHA256).Hash
Write-Output ("ZIP: {0} | {1} bytes | SHA256={2}" -f $zipInfo.FullName, $zipInfo.Length, $zipHash)
Write-Output ("DLL: {0} bytes | SHA256={1}" -f (Get-Item -LiteralPath (Join-Path $verBundleDir "version.dll")).Length, $dllHash)
Write-Output ("JSON: {0} bytes | SHA256={1}" -f (Get-Item -LiteralPath (Join-Path $verBundleDir "runtime_patch_delta.json")).Length, $jsonHash)
