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
$vertBg = Join-Path $assetsDir "guide_vertical_bg.jpg"
$bg4k = Join-Path $assetsDir "guide_4k_bg.jpg"
$vertTpl = Join-Path $assetsDir "guide_vertical_template.html"
$tpl4k = Join-Path $assetsDir "guide_4k_template.html"
$fontReg = Join-Path $repoRoot "kb\old_beta\fonts\NotoSerifSC-Regular.otf"
$fontBold = Join-Path $repoRoot "kb\old_beta\fonts\NotoSerifSC-Bold.otf"

foreach ($req in @($dllSrc, $jsonSrc, $exampleSrc, $vertBg, $bg4k, $vertTpl, $tpl4k, $fontReg, $fontBold)) {
    if (-not (Test-Path $req)) {
        throw "Missing required asset/artifact: $req"
    }
}

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$readmeText = @"
《恶意不息 (No Rest for the Wicked)》Open Beta 简繁双语汉化优化补丁 $Version
免 MelonLoader / 免联网 / 零运行库依赖，1 秒安装与卸载（同一补丁包同时支持简体中文与繁体中文）

安装步骤：
1. 下载并解压 NRFW_OpenBeta_ZH_${Version}_Standalone.zip。
2. 在 Steam 中右键游戏 《恶意不息》 -> 管理 -> 浏览本地文件，打开游戏根目录（能看到 NoRestForTheWicked.exe 的文件夹）。
3. 把解压出来的 version.dll 和 runtime_patch_delta.json 两个文件复制进这个根目录即可。
4. 从 Steam 正常启动游戏：在游戏设置中选择「简体中文」或「繁体中文」，补丁均会自动匹配并加载对应的精校译文；切换语言时界面会实时自动切换（切回英文等其他语言时也会自动还原）。

游戏内快捷键（简体中文 / 繁体中文模式均适用）：
- F8：随时一键切换「官方原版译文 / 本优化补丁」并实时刷新界面，方便直接对比效果。
- F9：热重载修改后的 runtime_patch_delta.json 并立即刷新界面。

卸载 / 还原原版：
- 退出游戏后，删除游戏根目录下的 version.dll、runtime_patch_delta.json（以及运行后生成的 nrfw_zh_patch.log）即可 100% 恢复官方原版，不留任何残留。

注意事项：
- 仅适用于 64 位 Windows + Steam Open Beta 客户端，不要重命名 version.dll。
- Steam Deck / Linux (Proton) 玩家同样只需复制上述两文件，并在 Steam 启动选项添加 WINEDLLOVERRIDES="version=n,b" %command% 即可。
- 部分杀软或 Windows Defender 可能会拦截未签名的 DLL，若进游戏后没有效果，检查杀软是否把 version.dll 隔离并添加到信任区即可。
"@

$stagingReadme = Join-Path $stagingDir "使用说明.txt"
[System.IO.File]::WriteAllText($stagingReadme, $readmeText, $utf8Bom)

$verBundleDir = Join-Path $distDir "NRFW_OpenBeta_ZH_${Version}_Standalone"
$verZipPath = Join-Path $distDir "NRFW_OpenBeta_ZH_${Version}_Standalone.zip"
if (Test-Path $verBundleDir) { Remove-Item -Recurse -Force $verBundleDir }
if (Test-Path $verZipPath) { Remove-Item -Force $verZipPath }
New-Item -ItemType Directory -Force -Path $verBundleDir | Out-Null

Copy-Item -Force $dllSrc (Join-Path $verBundleDir "version.dll")
Copy-Item -Force $jsonSrc (Join-Path $verBundleDir "runtime_patch_delta.json")
Copy-Item -Force $stagingReadme (Join-Path $verBundleDir "使用说明.txt")
Copy-Item -Force $exampleSrc (Join-Path $verBundleDir "示例图.png")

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

Compress-Archive -Path (Join-Path $verBundleDir "*") -DestinationPath $verZipPath -CompressionLevel Optimal

Write-Output ("Packaged OK: {0}" -f $verBundleDir)
$newtonsoftDll = Join-Path $repoRoot "tools\bin\Newtonsoft.Json.dll"
if (Test-Path $newtonsoftDll) {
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
foreach ($item in (Get-ChildItem $verBundleDir | Sort-Object Name)) {
    Write-Output ("  - {0} ({1} bytes)" -f $item.Name, $item.Length)
}
$zipInfo = Get-Item $verZipPath
$zipHash = (Get-FileHash -Path $verZipPath -Algorithm SHA256).Hash
$dllHash = (Get-FileHash -Path (Join-Path $verBundleDir "version.dll") -Algorithm SHA256).Hash
$jsonHash = (Get-FileHash -Path (Join-Path $verBundleDir "runtime_patch_delta.json") -Algorithm SHA256).Hash
Write-Output ("ZIP: {0} | {1} bytes | SHA256={2}" -f $zipInfo.FullName, $zipInfo.Length, $zipHash)
Write-Output ("DLL: {0} bytes | SHA256={1}" -f (Get-Item (Join-Path $verBundleDir "version.dll")).Length, $dllHash)
Write-Output ("JSON: {0} bytes | SHA256={1}" -f (Get-Item (Join-Path $verBundleDir "runtime_patch_delta.json")).Length, $jsonHash)
