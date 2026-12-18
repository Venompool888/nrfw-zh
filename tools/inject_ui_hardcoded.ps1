param(
    [string]$UiOverridesPath = "",
    [string[]]$TargetPatchJsonPaths = @()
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

foreach ($target in $TargetPatchJsonPaths) {
    if (-not (Test-Path $target)) { continue }
    $patchObj = [Newtonsoft.Json.Linq.JObject]::Parse([System.IO.File]::ReadAllText($target, $utf8NoBom))
    $patchObj["by_ui_text"] = $byUiText.DeepClone()
    $patchObj["by_ui_named_text"] = $byUiNamed.DeepClone()

    $outJson = $patchObj.ToString([Newtonsoft.Json.Formatting]::None)
    [System.IO.File]::WriteAllText($target, $outJson, $utf8NoBom)
    $byIdCount = ([Newtonsoft.Json.Linq.JObject]$patchObj["by_id"]).Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $uiTextCount = $byUiText.Properties() | Measure-Object | Select-Object -ExpandProperty Count
    $uiNamedCount = $byUiNamed.Properties() | Measure-Object | Select-Object -ExpandProperty Count
    Write-Output ("Injected UI hardcoded overrides into {0} (by_id={1}, by_ui_text={2}, by_ui_named_text={3})" -f `
        $target, $byIdCount, $uiTextCount, $uiNamedCount)
}
