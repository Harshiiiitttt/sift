param([Parameter(ValueFromRemainingArguments = $true)][string[]]$FlutterArguments)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $root '.tools'
$flutter = Join-Path $tools 'flutter\bin\flutter.bat'
if (-not (Test-Path -LiteralPath $flutter)) {
    $flutter = (Get-Command flutter.bat -ErrorAction Stop).Source
}
$names = 'PUB_CACHE','GRADLE_USER_HOME','TEMP','TMP','FLUTTER_SUPPRESS_ANALYTICS'
$saved = @{}
foreach ($name in $names) {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
Push-Location $root
try {
    $env:PUB_CACHE = Join-Path $tools 'pub'
    $env:GRADLE_USER_HOME = Join-Path $tools 'gradle'
    $env:TEMP = Join-Path $tools 'temp'
    $env:TMP = $env:TEMP
    $env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
    New-Item -ItemType Directory -Force -Path $env:TEMP | Out-Null
    & $flutter @FlutterArguments
    $status = $LASTEXITCODE
} finally {
    Pop-Location
    foreach ($name in $names) {
        [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process')
    }
}
exit $status
