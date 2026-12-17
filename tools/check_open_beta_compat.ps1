param(
    [string]$GameDir = "D:\SteamLibrary\steamapps\common\NoRestForTheWicked"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$binDir = Join-Path $PSScriptRoot "bin"
Add-Type -Path (Join-Path $binDir "AssetsTools.NET.dll")
Add-Type -Path (Join-Path $binDir "Mono.Cecil.dll")

Write-Host "=== Pre-Flight Compatibility Check: $GameDir ==="
if (-not (Test-Path $GameDir)) { throw "GameDir not found: $GameDir" }
$dataDir = Join-Path $GameDir "NoRestForTheWicked_Data"
if (-not (Test-Path $dataDir)) { throw "NoRestForTheWicked_Data not found under $GameDir" }

# 1. app.info
$appInfoPath = Join-Path $dataDir "app.info"
if (Test-Path $appInfoPath) {
    $appInfo = (Get-Content $appInfoPath -Encoding UTF8) -join " / "
    Write-Host "[1] app.info         : $appInfo"
} else {
    Write-Warning "[1] app.info missing"
}

# 2. Unity version + SC font check in resources.assets
$am = New-Object AssetsTools.NET.Extra.AssetsManager
$ggmPath = Join-Path $dataDir "globalgamemanagers.assets"
$resPath = Join-Path $dataDir "resources.assets"
if (Test-Path $ggmPath) {
    $ggm = $am.LoadAssetsFile($ggmPath, $false)
    Write-Host "[2] UnityVersion     : $($ggm.file.Metadata.UnityVersion)"
}
$scFonts = @()
if (Test-Path $resPath) {
    $res = $am.LoadAssetsFile($resPath, $false)
    foreach ($info in $res.file.AssetInfos) {
        if ($info.TypeId -ne 128) { continue }
        $res.file.Reader.Position = $info.GetAbsoluteByteOffset($res.file)
        $fn = $res.file.Reader.ReadCountStringInt32()
        if ($fn -match 'NotoSerifSC') { $scFonts += $fn }
    }
}
$am.UnloadAll($true)
if ($scFonts.Count -gt 0) {
    Write-Host "[3] Embedded SC Fonts: $($scFonts -join ', ') (built-in)"
} else {
    Write-Warning "[3] Embedded SC Fonts: NONE (Mod will inject backed-up NotoSerifSC-Regular.otf from kb/old_beta/fonts)"
}

# 3. Bundle inventory + sample TypeTree localization schema check
$aaDir = Join-Path $dataDir "StreamingAssets\aa\StandaloneWindows64"
$bundles = Get-ChildItem $aaDir -Filter "*.bundle" -ErrorAction SilentlyContinue | Sort-Object Name
Write-Host "[4] Bundle count     : $($bundles.Count)"
$sampleBun = $bundles | Where-Object { $_.Name -match 'static_assets_all|qdb_assets_all' } | Select-Object -First 1
if ($sampleBun) {
    $bun = $am.LoadBundleFile($sampleBun.FullName, $false)
    $afi = $am.LoadAssetsFileFromBundle($bun, 0, $false)
    $lmFound = 0
    $hasZhCn = $false
    for ($i = 0; $i -lt $afi.file.Metadata.TypeTreeTypes.Count; $i++) {
        $tt = $afi.file.Metadata.TypeTreeTypes[$i]
        if ($tt.TypeId -ne 114 -or $tt.Nodes -eq $null) { continue }
        $hasId = $false; $hasEn = $false; $zh = $false
        foreach ($n in $tt.Nodes) {
            if ($n.Level -ne 1) { continue }
            $nm = $n.GetNameString($tt.StringBufferBytes)
            $tp = $n.GetTypeString($tt.StringBufferBytes)
            if ($nm -eq "Id" -and $tp -eq "string") { $hasId = $true }
            elseif ($nm -eq "English" -and $tp -eq "string") { $hasEn = $true }
            elseif ($nm -eq "SimplifiedChinese") { $zh = $true }
        }
        if ($hasId -and $hasEn) {
            $cnt = ($afi.file.AssetInfos | Where-Object { $_.TypeIdOrIndex -eq $i }).Count
            $lmFound += $cnt
            if ($zh) { $hasZhCn = $true }
        }
    }
    $am.UnloadAll($true)
    $modeStr = if ($hasZhCn) { "multilingual" } else { "english_only" }
    Write-Host "[5] Sample schema    : $($sampleBun.Name) -> LocalizedMessage=$lmFound, mode=$modeStr"
} else {
    Write-Warning "[5] No static_assets_all or qdb_assets_all bundle found for quick schema sample"
}

# 4. MelonLoader Il2Cpp hook verification
$il2Dir = Join-Path $GameDir "MelonLoader\Il2CppAssemblies"
$forsakenDll = Join-Path $il2Dir "Il2Cpp__forsaken.dll"
$tmpDll = Join-Path $il2Dir "Unity.TextMeshPro.dll"
if ((Test-Path $forsakenDll) -and (Test-Path $tmpDll)) {
    $asm = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($forsakenDll)
    $checks = @(
        @{ Type="Il2CppMoon.Forsaken.LocalizedMessage"; Method="Moon_Forsaken_ILocalizedMessage_GetLocalizedRawText" },
        @{ Type="Il2CppMoon.Forsaken.LocalizedMessage"; Method="Moon_Forsaken_ILocalizedMessage_GetLocalizedText" },
        @{ Type="Il2CppMoon.Forsaken.LocalizedMessageExtensions"; Method="GetRawText" },
        @{ Type="Il2CppMoon.Forsaken.LocalizedTextAsset"; Method="GetText" },
        @{ Type="Il2CppMoon.Forsaken.SettingsFonts"; Method="SetPreferredFallbackLanguage" },
        @{ Type="Il2CppMoon.Forsaken.MaterialFromLanguage"; Method="Localize" }
    )
    $allOk = $true
    foreach ($c in $checks) {
        $t = $asm.MainModule.GetType($c.Type)
        $m = if ($t) { $t.Methods | Where-Object { $_.Name -eq $c.Method } | Select-Object -First 1 } else { $null }
        if ($m) {
            Write-Host "    [HOOK OK] $($c.Type).$($c.Method)"
        } else {
            Write-Warning "    [HOOK MISSING] $($c.Type).$($c.Method)"
            $allOk = $false
        }
    }

    $tmpAsm = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($tmpDll)
    $tfa = $tmpAsm.MainModule.GetType("Il2CppTMPro.TMP_FontAsset")
    $cfa = if ($tfa) { $tfa.Methods | Where-Object { $_.Name -eq "CreateFontAsset" -and $_.Parameters.Count -eq 9 } | Select-Object -First 1 } else { $null }
    if ($cfa) {
        Write-Host "    [FONT OK] Il2CppTMPro.TMP_FontAsset.CreateFontAsset(9 args)"
    } else {
        Write-Warning "    [FONT MISSING] Il2CppTMPro.TMP_FontAsset.CreateFontAsset(9 args)"
        $allOk = $false
    }
    if (-not $allOk) { throw "One or more Mod hooks missing in $il2Dir" }
} else {
    Write-Warning "[6] MelonLoader\Il2CppAssemblies not found yet (install MelonLoader and run game once to verify runtime hooks)."
}

Write-Host "=== Pre-Flight Compatibility Check PASSED ==="
