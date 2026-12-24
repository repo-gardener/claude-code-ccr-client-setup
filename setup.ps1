$ErrorActionPreference = 'Stop'

function Read-ClientToken {
    if ($env:CCR_CLIENT_TOKEN) {
        return $env:CCR_CLIENT_TOKEN.Trim()
    }

    $secure = Read-Host 'CCR client token (input hidden)' -AsSecureString
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer).Trim()
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
}

$baseUrl = $env:CCR_BASE_URL
if (-not $baseUrl) {
    $baseUrl = (Read-Host 'CCR base URL').Trim()
}
$baseUrl = $baseUrl.Trim().TrimEnd('/')

$uri = $null
if (-not [Uri]::TryCreate($baseUrl, [UriKind]::Absolute, [ref]$uri) -or
    $uri.Scheme -notin @('http', 'https') -or
    -not $uri.Host -or $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
    throw 'CCR URL must be an absolute http(s) URL without credentials, query, or fragment.'
}

$token = Read-ClientToken
if (-not $token) {
    throw 'CCR client token cannot be empty.'
}

$model = $env:CCR_MODEL
if (-not $model) {
    $model = Read-Host 'Default Claude model [glm-5.3-flash]'
    if (-not $model) { $model = 'glm-5.3-flash' }
}

$settingsPath = $env:CLAUDE_SETTINGS_PATH
if (-not $settingsPath) {
    $settingsPath = Join-Path $HOME '.claude/settings.json'
}
$settingsPath = [IO.Path]::GetFullPath($settingsPath)
$settingsDir = Split-Path -Parent $settingsPath
New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null

if (Test-Path -LiteralPath $settingsPath) {
    try {
        $settings = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    catch {
        throw "Could not read valid JSON from $settingsPath. $($_.Exception.Message)"
    }
    if ($null -eq $settings -or $settings -is [Array]) {
        throw "Expected a JSON object in $settingsPath."
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupPath = "$settingsPath.backup-$stamp"
    $suffix = 1
    while (Test-Path -LiteralPath $backupPath) {
        $backupPath = "$settingsPath.backup-$stamp-$suffix"
        $suffix++
    }
    Copy-Item -LiteralPath $settingsPath -Destination $backupPath
}
else {
    $settings = [pscustomobject]@{}
    $backupPath = $null
}

$envProperty = $settings.PSObject.Properties['env']
if ($null -eq $envProperty) {
    $settings | Add-Member -MemberType NoteProperty -Name env -Value ([pscustomobject]@{})
    $envObject = $settings.env
}
else {
    $envObject = $envProperty.Value
}
if ($null -eq $envObject -or $envObject -is [Array] -or $envObject -is [string]) {
    throw 'The existing "env" setting must be a JSON object.'
}

$envValues = [ordered]@{
    ANTHROPIC_BASE_URL = $baseUrl
    ANTHROPIC_AUTH_TOKEN = $token
    ANTHROPIC_DEFAULT_SONNET_MODEL = $(if ($env:CCR_SONNET_MODEL) { $env:CCR_SONNET_MODEL } else { 'glm-4.7' })
    ANTHROPIC_DEFAULT_OPUS_MODEL = $(if ($env:CCR_OPUS_MODEL) { $env:CCR_OPUS_MODEL } else { 'glm-5.2[1m]' })
    ANTHROPIC_DEFAULT_FABLE_MODEL = $(if ($env:CCR_FABLE_MODEL) { $env:CCR_FABLE_MODEL } else { 'glm-5.3' })
    ANTHROPIC_DEFAULT_HAIKU_MODEL = $(if ($env:CCR_HAIKU_MODEL) { $env:CCR_HAIKU_MODEL } else { 'glm-4.7' })
    ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME = 'GLM 4.7'
    ANTHROPIC_DEFAULT_HAIKU_MODEL_DESCRIPTION = 'GLM 4.7 via Claude Code Router'
    ANTHROPIC_CUSTOM_MODEL_OPTION = $(if ($env:CCR_FAST_MODEL) { $env:CCR_FAST_MODEL } else { 'glm-5.3-flash' })
    ANTHROPIC_CUSTOM_MODEL_OPTION_NAME = 'GLM 5.3 Flash'
    ANTHROPIC_CUSTOM_MODEL_OPTION_DESCRIPTION = 'GLM 5.3 Flash via Claude Code Router'
    CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY = '1'
}

foreach ($key in $envValues.Keys) {
    $property = $envObject.PSObject.Properties[$key]
    if ($null -eq $property) {
        $envObject | Add-Member -MemberType NoteProperty -Name $key -Value $envValues[$key]
    }
    else {
        $envObject.$key = $envValues[$key]
    }
}

$modelProperty = $settings.PSObject.Properties['model']
if ($null -eq $modelProperty) {
    $settings | Add-Member -MemberType NoteProperty -Name model -Value $model
}
else {
    $settings.model = $model
}

$json = ConvertTo-Json -InputObject $settings -Depth 100
$tempPath = Join-Path $settingsDir ('.settings.json.' + [Guid]::NewGuid().ToString('N') + '.tmp')
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($tempPath, $json + [Environment]::NewLine, $utf8NoBom)
Move-Item -LiteralPath $tempPath -Destination $settingsPath -Force

Write-Host "Updated Claude Code settings: $settingsPath"
if ($backupPath) { Write-Host "Backup saved: $backupPath" }
Write-Host "CCR endpoint: $baseUrl"
Write-Host "Default model: $model"
Write-Host 'Provider credentials were not requested or copied.'
