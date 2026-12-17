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
$bundles = @(Get-ChildItem $aaDir -Filter "*.bundle" -ErrorAction SilentlyContinue | Sort-Object Name)
Write-Host "[4] Bundle count     : $($bundles.Count)"
$lmFound = 0
$sampleBun = $bundles | Where-Object { $_.Name -match 'static_assets_all|qdb_assets_all' } | Select-Object -First 1
if ($sampleBun) {
    $bun = $am.LoadBundleFile($sampleBun.FullName, $false)
    $afi = $am.LoadAssetsFileFromBundle($bun, 0, $false)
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
    $modeStr = if ($lmFound -eq 0) { "unknown" } elseif ($hasZhCn) { "multilingual" } else { "english_only" }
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
    $tmpAsm = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($tmpDll)
    # Match the actual overloads used by NRFWChinesePatch, including both GetText hooks.
    $lang = "Il2CppMoon.Forsaken.Language"
    $lm = "Il2CppMoon.Forsaken.LocalizedMessage"
    $asset = "Il2CppMoon.Forsaken.LocalizedTextAsset"
    $font = "Il2CppTMPro.TMP_FontAsset"
    $checks = @(
        @{ Type=$lm; Signature="Moon_Forsaken_ILocalizedMessage_GetLocalizedRawText($lang)"; Return="System.String" },
        @{ Type=$lm; Signature="Moon_Forsaken_ILocalizedMessage_GetLocalizedText($lang,Il2CppQuantum.HeroGender,System.String)"; Return="System.String" },
        @{ Type="Il2CppMoon.Forsaken.LocalizedMessageExtensions"; Signature="GetRawText($lm,$lang)"; Return="System.String" },
        @{ Type=$asset; Signature="GetText()"; Return="System.String" },
        @{ Type=$asset; Signature="GetText($lang,System.String)"; Return="System.String" },
        @{ Type="Il2CppMoon.Forsaken.SettingsFonts"; Signature="SetPreferredFallbackLanguage()"; Return="System.Void" },
        @{ Type="Il2CppMoon.Forsaken.MaterialFromLanguage"; Signature="Localize()"; Return="System.Void" },
        @{ Type=$font; Signature="CreateFontAsset(System.String,System.Int32,System.Int32,System.Int32,UnityEngine.TextCore.LowLevel.GlyphRenderMode,System.Int32,System.Int32,Il2CppTMPro.AtlasPopulationMode,System.Boolean)"; Return=$font }
    )
    $allOk = $true
    try {
        foreach ($c in $checks) {
            $module = if ($c.Type -eq $font) { $tmpAsm.MainModule } else { $asm.MainModule }
            $type = $module.GetType($c.Type)
            $expected = "$($c.Return) $($c.Type)::$($c.Signature)"
            if ($type -and $type.Methods.FullName -ccontains $expected) {
                Write-Host "    [OK] $expected"
            } else {
                Write-Warning "    [MISSING] $expected"
                $allOk = $false
            }
        }
    } finally {
        $asm.Dispose()
        $tmpAsm.Dispose()
    }
    if (-not $allOk) { throw "One or more required signatures missing in $il2Dir" }
} else {
    Write-Warning "INCOMPLETE: Install MelonLoader, launch the game once and recheck Il2CppAssemblies."
    exit 2
}
if ($lmFound -eq 0) {
    Write-Warning "INCOMPLETE: No LocalizedMessage in the sample. Check the full extraction manifest."
    exit 2
}

Write-Host "=== Static pre-flight PASSED. Verify text and fonts in game. ==="
