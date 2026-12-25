param(
    [string]$UiOverridesPath = "",
    [string[]]$TargetPatchJsonPaths = @(),
    [string]$PatchVersion = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $scriptDir
$newtonsoftPath = Join-Path $scriptDir "bin\Newtonsoft.Json.dll"
Add-Type -Path $newtonsoftPath

if (-not $UiOverridesPath) {
    $UiOverridesPath = Join-Path $repoRoot "kb\patches\open_beta\overrides\ui_hardcoded_overrides.json"
}
if ($TargetPatchJsonPaths.Count -eq 0) {
    $TargetPatchJsonPaths = @(
        (Join-Path $repoRoot "kb\patches\open_beta\output\runtime_patch_delta.json"),
        (Join-Path $repoRoot "kb\patches\open_beta\output\runtime_patch.json")
    )
}

if (-not (Test-Path $UiOverridesPath)) {
    throw "UI overrides file not found: $UiOverridesPath"
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$uiObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($UiOverridesPath, $utf8NoBom))
$byUiText = [Newtonsoft.Json.Linq.JObject]$uiObj["by_ui_text"]
$byUiNamed = [Newtonsoft.Json.Linq.JObject]$uiObj["by_ui_named_text"]
$uiTwObj = $uiObj["zh_tw"] -as [Newtonsoft.Json.Linq.JObject]

foreach ($target in $TargetPatchJsonPaths) {
    if (-not (Test-Path $target)) { continue }
    $patchObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($target, $utf8NoBom))
    if (-not [string]::IsNullOrWhiteSpace($PatchVersion)) {
        $patchObj["patch_version"] = New-Object Newtonsoft.Json.Linq.JValue ($PatchVersion.Trim())
    }
    $patchObj["by_ui_text"] = $byUiText.DeepClone()
    $patchObj["by_ui_named_text"] = $byUiNamed.DeepClone()

    $twInfo = ""
    $patchTwObj = $patchObj["zh_tw"] -as [Newtonsoft.Json.Linq.JObject]
    if ($null -ne $uiTwObj -and $null -ne $patchTwObj) {
        $twUiText = $uiTwObj["by_ui_text"] -as [Newtonsoft.Json.Linq.JObject]
        $twUiNamed = $uiTwObj["by_ui_named_text"] -as [Newtonsoft.Json.Linq.JObject]
        if ($null -ne $twUiText) { $patchTwObj["by_ui_text"] = $twUiText.DeepClone() }
        if ($null -ne $twUiNamed) { $patchTwObj["by_ui_named_text"] = $twUiNamed.DeepClone() }

        $twByIdCount = if ($patchTwObj["by_id"] -is [Newtonsoft.Json.Linq.JObject]) {
            ([Newtonsoft.Json.Linq.JObject]$patchTwObj["by_id"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
        } else { 0 }
        $twUiTextCount = if ($null -ne $twUiText) {
            $twUiText.Properties() | Measure-Object | Select-Object -ExpandProperty Count
        } else { 0 }
        $twUiNamedCount = if ($null -ne $twUiNamed) {
            $twUiNamed.Properties() | Measure-Object | Select-Object -ExpandProperty Count
        } else { 0 }
        $twInfo = " | zh_tw: by_id={0}, by_ui_text={1}, by_ui_named_text={2}" -f $twByIdCount, $twUiTextCount, $twUiNamedCount
    }

    $outJson = $patchObj.ToString([Newtonsoft.Json.Formatting]::None)
    [System.IO.File]::WriteAllText($target, $outJson, $utf8NoBom)
    $byIdCount = ([Newtonsoft.Json.Linq.JObject]$patchObj["by_id"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $uiTextCount = $byUiText.Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $uiNamedCount = $byUiNamed.Properties() | Measure-Object | Select-Object -ExpandProperty Count
    Write-Output ("Injected UI hardcoded overrides into {0} (zh_cn: by_id={1}, by_ui_text={2}, by_ui_named_text={3}{4})" -f `
        $target, $byIdCount, $uiTextCount, $uiNamedCount, $twInfo)
}
