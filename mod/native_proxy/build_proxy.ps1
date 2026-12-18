param(
    [string]$ZigExe = ""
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

$readme = @"
《恶意不息 (No Rest for the Wicked)》Open Beta 独立汉化优化补丁 (免 MelonLoader 版)

【适用版本】
- 仅适用于 Steam【Open Beta 联机公测版（BuildID 36789+）】，请勿放入旧抢先体验正式版目录。

【特点】
- 零依赖、免 MelonLoader、不联网下载运行库，直接拖放即可使用。
- 已包含针对 Open Beta (Unity 6 IL2CPP) 的 $byIdFormatted 条精选多语言优化与补全翻译（另含 $textAssetsCount 项文本资源补全）。
- 额外修复官方 UI 预制体中漏绑多语言组件的硬编码英文（共 $uiTotalCount 处，含 FARMING 农耕页签、FILTER: TEXT 筛选标签、瘟疫脓液 CLAIM 领取按钮等），并支持 F8 双向热切换。

【Windows 安装方法（1 秒安装）】
1. 在 Steam 中右键 Open Beta 客户端 -> 管理 -> 浏览本地文件，打开游戏根目录（能看到 NoRestForTheWicked.exe 的文件夹）。
2. 将本文件夹内的以下两个文件复制到游戏根目录中：
   - version.dll
   - runtime_patch_delta.json
3. 像往常一样启动游戏，确保游戏内语言设置为“简体中文”即可生效。

【Steam Deck / Linux (Proton) 安装方法】
1. 切换到桌面模式或通过文件管理器，将 version.dll 和 runtime_patch_delta.json 复制到 Open Beta 游戏根目录（NoRestForTheWicked.exe 所在目录）。
2. 在 Steam 中打开游戏【属性 -> 通用 -> 启动选项】，填入以下命令行：
   WINEDLLOVERRIDES="version=n,b" %command%
3. 启动游戏并确认游戏内语言设置为“简体中文”即可生效。

【游戏内快捷键】
- F8：实时切换“官方原版简中”与“本优化补丁”并立即刷新界面（含硬编码 UI 双向同步切换，适合录屏对比）。
- F9：热重载修改后的 runtime_patch_delta.json 并立即刷新界面。

【卸载方法（1 秒还原）】
- 退出游戏后，删除游戏根目录下的 version.dll、runtime_patch_delta.json（以及运行后生成的 nrfw_zh_patch.log）即可完全恢复原版（Steam Deck 请同步清空启动选项）。

【故障排查】
- 首次启动游戏后，根目录（若无写入权限则回退至 %LOCALAPPDATA%\NRFWChinesePatch）会生成 nrfw_zh_patch.log；如果未生效或遇到问题，请附上该日志文件反馈。
"@
[System.IO.File]::WriteAllText((Join-Path $bundleDir "使用说明.txt"), $readme, (New-Object System.Text.UTF8Encoding($true)))

$dllInfo = Get-Item $outDll
Write-Output ("Built OK: {0} ({1} bytes)" -f $dllInfo.FullName, $dllInfo.Length)
Write-Output ("Patch Counts: by_id={0}, text_assets={1}, by_ui_text={2}, by_ui_named_text={3}" -f $byIdCount, $textAssetsCount, $uiTextCount, $uiNamedCount)
Write-Output ("Bundle OK: {0}" -f $bundleDir)
