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

& $ZigExe c++ -target x86_64-windows-gnu -mcpu=x86_64 -shared -O2 -fno-exceptions -fno-rtti -s $defFile @objs -lkernel32 "-Wl,--out-implib,$implibPath" -o $outDll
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
$patchObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($patchJsonSrc, $utf8NoBom))
$byIdCount = ([Newtonsoft.Json.Linq.JObject]$patchObj["by_id"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
$uiTextCount = ([Newtonsoft.Json.Linq.JObject]$patchObj["by_ui_text"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
$uiNamedCount = ([Newtonsoft.Json.Linq.JObject]$patchObj["by_ui_named_text"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
$textAssetsCount = ([Newtonsoft.Json.Linq.JObject]$patchObj["text_assets"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
$uiTotalCount = $uiTextCount + $uiNamedCount
$byIdFormatted = $byIdCount.ToString("N0", [System.Globalization.CultureInfo]::InvariantCulture)

Copy-Item -Force $outDll (Join-Path $bundleDir "version.dll")
Copy-Item -Force $patchJsonSrc (Join-Path $bundleDir "runtime_patch_delta.json")

$cppText = [System.IO.File]::ReadAllText($cppSrc, $utf8NoBom)
$verMatch = [regex]::Match($cppText, 'kProxyVersion\s*=\s*"([^"]+)"')
$ver = if ($verMatch.Success) { $verMatch.Groups[1].Value -replace '-standalone$', '' } else { "v0.0.0" }
if ($ver -notmatch '^v') { $ver = "v$ver" }

$readme = @"
《恶意不息 (No Rest for the Wicked)》Open Beta 汉化优化补丁 $ver
免 MelonLoader / 免联网 / 零运行库依赖，1 秒安装与卸载

安装步骤：
1. 下载并解压 NRFW_OpenBeta_ZH_${ver}_Standalone.zip。
2. 在 Steam 中右键游戏 《恶意不息》 -> 管理 -> 浏览本地文件，打开游戏根目录（能看到 NoRestForTheWicked.exe 的文件夹）。
3. 把解压出来的 version.dll 和 runtime_patch_delta.json 两个文件复制进这个根目录即可。
4. 从 Steam 正常启动游戏，在游戏设置里确保语言为 简体中文 即可自动生效。

游戏内快捷键：
- F8：随时一键切换「官方原版简中 / 本优化补丁」并实时刷新界面，方便直接对比效果。

卸载 / 还原原版：
- 退出游戏后，删除游戏根目录下的 version.dll、runtime_patch_delta.json（以及运行后生成的 nrfw_zh_patch.log）即可 100% 恢复官方原版，不留任何残留。

注意事项：
- 仅适用于 64 位 Windows + Steam Open Beta 客户端，不要重命名 version.dll。
- 部分杀软或 Windows Defender 可能会拦截未签名的 DLL，若进游戏后没有效果，检查杀软是否把 version.dll 隔离并添加到信任区即可。
"@
[System.IO.File]::WriteAllText((Join-Path $bundleDir "使用说明.txt"), $readme, (New-Object System.Text.UTF8Encoding($true)))

$dllInfo = Get-Item $outDll
Write-Output ("Built OK: {0} ({1} bytes)" -f $dllInfo.FullName, $dllInfo.Length)
Write-Output ("Patch Counts: by_id={0}, text_assets={1}, by_ui_text={2}, by_ui_named_text={3}" -f $byIdCount, $textAssetsCount, $uiTextCount, $uiNamedCount)
Write-Output ("Bundle OK: {0}" -f $bundleDir)

if (-not $SkipPackage) {
    $pkgScript = Join-Path $modDir "package_standalone.ps1"
    if (Test-Path $pkgScript) {
        powershell -NoProfile -ExecutionPolicy Bypass -File $pkgScript -Version $ver
        if ($LASTEXITCODE -ne 0) { throw "Failed running package_standalone.ps1" }
    }
}
