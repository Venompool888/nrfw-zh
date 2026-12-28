param(
    [string]$ZigExe = "",
    [switch]$SkipPackage
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$modDir = Split-Path -Parent $scriptDir
$repoRoot = Split-Path -Parent $modDir

if (-not $ZigExe) {
    $cmd = Get-Command zig -ErrorAction SilentlyContinue
    if ($cmd) {
        $ZigExe = $cmd.Source
    }
}
if (-not $ZigExe) {
    $candidates = @(
        "$env:LOCALAPPDATA\Programs\zig\*\zig.exe",
        "$env:LOCALAPPDATA\Programs\zig\zig.exe",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\zig.zig*\*\zig.exe",
        "$env:LOCALAPPDATA\Microsoft\WindowsApps\zig.exe",
        "$env:ProgramFiles\zig\zig.exe"
    )
    foreach ($pat in $candidates) {
        $found = Get-Item $pat -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) {
            $ZigExe = $found.FullName
            break
        }
    }
}
if (-not $ZigExe -or -not (Test-Path $ZigExe)) {
    throw "Could not find zig.exe. Install zig or pass -ZigExe."
}

$mhRoot = Join-Path $scriptDir "third_party\minhook"
if (-not (Test-Path (Join-Path $mhRoot "include\MinHook.h"))) {
    throw "MinHook not found at $mhRoot"
}

$standaloneDir = Join-Path $modDir "dist\standalone"
$bundleDir = Join-Path $modDir "dist\NRFW_OpenBeta_ZH_Standalone"
$objDir = Join-Path $scriptDir "build_obj"
New-Item -ItemType Directory -Force -Path $standaloneDir, $bundleDir, $objDir | Out-Null

# Clean up any stale buffer.lib artifacts from earlier builds
foreach ($staleLib in @(
    (Join-Path $standaloneDir "buffer.lib"),
    (Join-Path $objDir "buffer.lib")
)) {
    if (Test-Path $staleLib) {
        Remove-Item -Force $staleLib
    }
}

$outDll = Join-Path $standaloneDir "version.dll"
$implibPath = Join-Path $objDir "version.lib"
$defFile = Join-Path $scriptDir "version.def"
$mhInc = Join-Path $mhRoot "include"

$cSources = @(
    (Join-Path $mhRoot "src\buffer.c"),
    (Join-Path $mhRoot "src\hook.c"),
    (Join-Path $mhRoot "src\trampoline.c"),
    (Join-Path $mhRoot "src\hde\hde64.c"),
    (Join-Path $scriptDir "version_proxy.c")
)

$objs = @()
foreach ($src in $cSources) {
    $objName = ([System.IO.Path]::GetFileNameWithoutExtension($src)) + ".o"
    $objPath = Join-Path $objDir $objName
    & $ZigExe cc -target x86_64-windows-gnu -mcpu=x86_64 -fno-strict-aliasing -O2 -c $src -I $mhInc -o $objPath
    if ($LASTEXITCODE -ne 0) { throw "Failed compiling $src" }
    $objs += $objPath
}

$cppSrc = Join-Path $scriptDir "nrfw_patch.cpp"
$cppObj = Join-Path $objDir "nrfw_patch.o"
& $ZigExe c++ -target x86_64-windows-gnu -mcpu=x86_64 -fno-strict-aliasing -std=c++20 -O2 -fno-exceptions -fno-rtti -c $cppSrc -I $mhInc -I $scriptDir -o $cppObj
if ($LASTEXITCODE -ne 0) { throw "Failed compiling $cppSrc" }
$objs += $cppObj

$rcSrc = Join-Path $scriptDir "version.rc"
if (Test-Path -LiteralPath $rcSrc -PathType Leaf) {
    $resObj = Join-Path $objDir "version.res"
    & $ZigExe rc /c 65001 /fo $resObj $rcSrc
    if ($LASTEXITCODE -ne 0) { throw "Failed compiling $rcSrc" }
    $objs += $resObj
}

& $ZigExe c++ -target x86_64-windows-gnu -mcpu=x86_64 -shared -O2 -fno-exceptions -fno-rtti $defFile @objs -lkernel32 "-Wl,--out-implib,$implibPath" -o $outDll
if ($LASTEXITCODE -ne 0) { throw "Failed linking $outDll" }

if (Test-Path (Join-Path $standaloneDir "buffer.lib")) {
    Remove-Item -Force (Join-Path $standaloneDir "buffer.lib")
}

$patchJsonSrc = Join-Path $repoRoot "kb\patches\open_beta\output\runtime_patch_delta.json"
if (-not (Test-Path $patchJsonSrc)) {
    throw "Missing patch json at $patchJsonSrc"
}

$injectScript = Join-Path $repoRoot "tools\inject_ui_hardcoded.ps1"
if (Test-Path $injectScript) {
    powershell -ExecutionPolicy Bypass -File $injectScript
    if ($LASTEXITCODE -ne 0) { throw "Failed running inject_ui_hardcoded.ps1" }
}

$newtonsoftDll = Join-Path $repoRoot "tools\bin\Newtonsoft.Json.dll"
if (-not (Test-Path $newtonsoftDll)) {
    throw "Missing Newtonsoft.Json.dll at $newtonsoftDll"
}
Add-Type -Path $newtonsoftDll
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function Get-JsonObjectPropertyCount {
    param([Newtonsoft.Json.Linq.JObject]$Obj, [string]$PropName)
    if ($null -eq $Obj) { return 0 }
    $child = $Obj[$PropName] -as [Newtonsoft.Json.Linq.JObject]
    if ($null -eq $child) { return 0 }
    return ($child.Properties() | Measure-Object | Select-Object -ExpandProperty Count)
}
$patchObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($patchJsonSrc, $utf8NoBom))
$byIdCount = Get-JsonObjectPropertyCount $patchObj "by_id"
$uiTextCount = Get-JsonObjectPropertyCount $patchObj "by_ui_text"
$uiNamedCount = Get-JsonObjectPropertyCount $patchObj "by_ui_named_text"
$textAssetsCount = Get-JsonObjectPropertyCount $patchObj "text_assets"
$uiTotalCount = $uiTextCount + $uiNamedCount
$byIdFormatted = $byIdCount.ToString("N0", [System.Globalization.CultureInfo]::InvariantCulture)

$zhTwObj = $patchObj["zh_tw"] -as [Newtonsoft.Json.Linq.JObject]
$twByIdCount = Get-JsonObjectPropertyCount $zhTwObj "by_id"
$twUiTextCount = Get-JsonObjectPropertyCount $zhTwObj "by_ui_text"
$twUiNamedCount = Get-JsonObjectPropertyCount $zhTwObj "by_ui_named_text"
$twTextAssetsCount = Get-JsonObjectPropertyCount $zhTwObj "text_assets"

Copy-Item -Force $outDll (Join-Path $bundleDir "version.dll")
Copy-Item -Force $patchJsonSrc (Join-Path $bundleDir "runtime_patch_delta.json")

$cppText = [System.IO.File]::ReadAllText($cppSrc, $utf8NoBom)
$verMatch = [regex]::Match($cppText, 'kProxyVersion\s*=\s*"([^"]+)"')
$ver = if ($verMatch.Success) { $verMatch.Groups[1].Value -replace '-standalone$', '' } else { "v0.0.0" }
if ($ver -notmatch '^v') { $ver = "v$ver" }

$readme = @"
《恶意不息 (No Rest for the Wicked)》Open Beta 简繁双语汉化优化补丁 $ver
免 MelonLoader / 免联网 / 零运行库依赖，1 秒安装与卸载（同一补丁包同时支持简体中文与繁体中文）

安装步骤：
1. 下载并解压 NRFW_OpenBeta_ZH_${ver}_Standalone.zip。
2. 在 Steam 中右键游戏 《恶意不息》 -> 管理 -> 浏览本地文件，打开游戏根目录（能看到 NoRestForTheWicked.exe 的文件夹）。
3. 把解压出来的 version.dll 和 runtime_patch_delta.json 两个文件复制进这个根目录即可。
4. 从 Steam 正常启动游戏：在游戏设置中选择「简体中文」或「繁体中文」，补丁均会自动匹配并加载对应的精校译文；切换语言时界面会实时自动切换（切回英文等其他语言时也会自动还原）。

默认自动启用（已取消 F8 / F9 热键占用）：
- 自 v0.3.6 起取消 F8 / F9 快捷键占位，彻底避免与游戏按键或其他 Mod 冲突；装好后选择「简体中文」或「繁體中文」即默认自动生效。
- 在游戏设置中切换「简体中文 ↔ 繁體中文 ↔ 英文」时，译文与主菜单角标均会实时切换或自动还原；后续更新补丁时退出游戏覆盖文件重启即可。

卸载 / 还原原版：
- 退出游戏后，删除游戏根目录下的 version.dll、runtime_patch_delta.json（以及运行后生成的 nrfw_zh_patch.log）即可 100% 恢复官方原版，不留任何残留。

与 MelonLoader / 玩法 Mod 共存：
- 只用汉化：照旧把 version.dll + runtime_patch_delta.json 放进游戏根目录，免 MelonLoader、零依赖。
- 汉化 + Mod 同开：直接安装 MelonLoader 0.7.x（默认使用 winmm.dll）并把 Mod 放进 Mods/，无需卸载或替换汉化补丁，二者自动共存。
- 提醒：切勿使用旧版或手动改名为 version.dll 的 MelonLoader（会直接覆盖汉化补丁），也不要在 Mods/ 中残留旧版 NRFWChinesePatch.dll。

注意事项：
- 仅适用于 64 位 Windows + Steam Open Beta 客户端，不要重命名 version.dll。
- Steam Deck / Linux (Proton) 玩家同样只需复制上述两文件，并在 Steam 启动选项添加 WINEDLLOVERRIDES="version=n,b" %command% 即可。
- 部分杀软或 Windows Defender 可能会拦截未签名的 DLL，若进游戏后没有效果，检查杀软是否把 version.dll 隔离并添加到信任区即可。
"@
[System.IO.File]::WriteAllText((Join-Path $bundleDir "使用说明.txt"), $readme, (New-Object System.Text.UTF8Encoding($true)))

$dllInfo = Get-Item $outDll
Write-Output ("Built OK: {0} ({1} bytes)" -f $dllInfo.FullName, $dllInfo.Length)
Write-Output ("Patch Counts [zh_cn]: by_id={0}, text_assets={1}, by_ui_text={2}, by_ui_named_text={3}" -f $byIdCount, $textAssetsCount, $uiTextCount, $uiNamedCount)
Write-Output ("Patch Counts [zh_tw]: by_id={0}, text_assets={1}, by_ui_text={2}, by_ui_named_text={3}" -f $twByIdCount, $twTextAssetsCount, $twUiTextCount, $twUiNamedCount)
Write-Output ("Bundle OK: {0}" -f $bundleDir)

if (-not $SkipPackage) {
    $pkgScript = Join-Path $modDir "package_standalone.ps1"
    if (Test-Path $pkgScript) {
        powershell -NoProfile -ExecutionPolicy Bypass -File $pkgScript -Version $ver
        if ($LASTEXITCODE -ne 0) { throw "Failed running package_standalone.ps1" }
    }
}
