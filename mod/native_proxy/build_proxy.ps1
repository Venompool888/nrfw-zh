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

$outDll = Join-Path $standaloneDir "version.dll"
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
    & $ZigExe cc -target x86_64-windows-gnu -O2 -c $src -I $mhInc -o $objPath
    if ($LASTEXITCODE -ne 0) { throw "Failed compiling $src" }
    $objs += $objPath
}

$cppSrc = Join-Path $scriptDir "nrfw_patch.cpp"
$cppObj = Join-Path $objDir "nrfw_patch.o"
& $ZigExe c++ -target x86_64-windows-gnu -std=c++20 -O2 -fno-exceptions -fno-rtti -c $cppSrc -I $mhInc -I $scriptDir -o $cppObj
if ($LASTEXITCODE -ne 0) { throw "Failed compiling $cppSrc" }
$objs += $cppObj

& $ZigExe c++ -target x86_64-windows-gnu -shared -O2 -fno-exceptions -fno-rtti -s $defFile @objs -lkernel32 -luser32 -o $outDll
if ($LASTEXITCODE -ne 0) { throw "Failed linking $outDll" }

$patchJsonSrc = Join-Path $repoRoot "kb\patches\open_beta\output\runtime_patch_delta.json"
if (-not (Test-Path $patchJsonSrc)) {
    throw "Missing patch json at $patchJsonSrc"
}

$injectScript = Join-Path $repoRoot "tools\inject_ui_hardcoded.ps1"
if (Test-Path $injectScript) {
    powershell -ExecutionPolicy Bypass -File $injectScript
    if ($LASTEXITCODE -ne 0) { throw "Failed running inject_ui_hardcoded.ps1" }
}

Copy-Item -Force $outDll (Join-Path $bundleDir "version.dll")
Copy-Item -Force $patchJsonSrc (Join-Path $bundleDir "runtime_patch_delta.json")

$readme = @"
《恶意不息 (No Rest for the Wicked)》Open Beta 独立汉化优化补丁 (免 MelonLoader 版)

【特点】
- 零依赖、免 MelonLoader、不联网下载运行库，直接拖放即可使用。
- 已包含针对 Open Beta (Unity 6 IL2CPP) 的 1,985 条精选多语言优化与补全翻译。
- 额外修复官方 UI 预制体中漏绑多语言组件的硬编码英文（如 FARMING 农耕页签、FILTER: TEXT 筛选标签、瘟疫脓液 CLAIM 领取按钮等），并支持 F8 双向热切换。

【安装方法（1 秒安装）】
1. 在 Steam 中右键游戏 -> 管理 -> 浏览本地文件，打开游戏根目录（能看到 NoRestForTheWicked.exe 的文件夹）。
2. 将本文件夹内的以下两个文件复制到游戏根目录中：
   - version.dll
   - runtime_patch_delta.json
3. 像往常一样启动游戏，确保游戏内语言设置为“简体中文”即可生效。

【游戏内快捷键】
- F8：实时切换“官方原版简中”与“本优化补丁”并立即刷新界面（含硬编码 UI 双向同步切换，适合录屏对比）。
- F9：热重载修改后的 runtime_patch_delta.json 并立即刷新界面。

【卸载方法（1 秒还原）】
- 退出游戏后，删除游戏根目录下的 version.dll、runtime_patch_delta.json（以及运行后生成的 nrfw_zh_patch.log）即可完全恢复原版。

【故障排查】
- 首次启动游戏后，根目录会生成 nrfw_zh_patch.log；如果未生效或遇到问题，请附上该日志文件反馈。
"@
[System.IO.File]::WriteAllText((Join-Path $bundleDir "使用说明.txt"), $readme, (New-Object System.Text.UTF8Encoding($false)))

$dllInfo = Get-Item $outDll
Write-Output ("Built OK: {0} ({1} bytes)" -f $dllInfo.FullName, $dllInfo.Length)
Write-Output ("Bundle OK: {0}" -f $bundleDir)
