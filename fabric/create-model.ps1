#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [guid]$WorkspaceId,

    [Parameter(Mandatory)]
    [guid]$MirrorId,

    [ValidateNotNullOrEmpty()]
    [string]$ModelName = 'Zero-Copy Sales and Churn',

    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
if ($WorkspaceId -eq [guid]::Empty -or $MirrorId -eq [guid]::Empty) {
    throw 'WorkspaceId and MirrorId must be nonzero GUIDs.'
}

$modelDir = Join-Path $PSScriptRoot 'model'
$files = @(Get-Item -LiteralPath (Join-Path $modelDir 'definition.pbism')) +
    @(Get-ChildItem -LiteralPath (Join-Path $modelDir 'definition') -Filter '*.tmdl' -File -Recurse |
        Sort-Object FullName)

$parts = foreach ($file in $files) {
    $partPath = [IO.Path]::GetRelativePath($modelDir, $file.FullName).Replace('\', '/')
    $content = [IO.File]::ReadAllText($file.FullName)
    if ($partPath -eq 'definition/model.tmdl') {
        if (-not ($content.Contains('__WORKSPACE_ID__') -and $content.Contains('__MIRROR_ID__'))) {
            throw 'The model template is missing its OneLake workspace or mirror placeholder.'
        }
        $content = $content.Replace('__WORKSPACE_ID__', $WorkspaceId.ToString()).
            Replace('__MIRROR_ID__', $MirrorId.ToString())
    }
    @{
        path = $partPath
        payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($content))
        payloadType = 'InlineBase64'
    }
}

$body = @{
    displayName = $ModelName
    description = 'Direct Lake demo over synthetic Databricks sales and churn tables.'
    definition = @{ format = 'TMDL'; parts = @($parts) }
} | ConvertTo-Json -Depth 8

if (-not $Apply) {
    $body
    return
}

$fabric = 'https://api.fabric.microsoft.com'
$token = az account get-access-token --resource $fabric --query accessToken --output tsv --only-show-errors
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token)) {
    throw 'Could not obtain a Fabric token. Run az login in the Fabric tenant and check the CLI error.'
}

$request = @{
    Headers = @{
        Authorization = "Bearer $token"
        'x-ms-fabric-skill' = 'semantic-model-authoring'
    }
    MaximumRedirection = 0
    TimeoutSec = 60
}
$createUrl = "$fabric/v1/workspaces/$WorkspaceId/semanticModels"
$response = Invoke-WebRequest @request -Method Post -Uri $createUrl -ContentType 'application/json' -Body $body

if ($response.StatusCode -eq 202) {
    $operationId = [guid]::Empty
    if (-not [guid]::TryParse(($response.Headers['x-ms-operation-id'] -join ''), [ref]$operationId)) {
        throw 'Fabric accepted creation without a valid operation ID. Check the workspace before rerunning.'
    }
    $operationUrl = "$fabric/v1/operations/$operationId"
    $deadline = [DateTimeOffset]::UtcNow.AddMinutes(10)
    do {
        $seconds = 0
        if (-not [int]::TryParse(($response.Headers['Retry-After'] -join ''), [ref]$seconds) -or $seconds -lt 1) {
            $seconds = 5
        }
        if ([DateTimeOffset]::UtcNow.AddSeconds($seconds) -ge $deadline) {
            throw "Model creation is still pending. Check operation $operationId before rerunning."
        }
        Start-Sleep -Seconds $seconds
        $response = Invoke-WebRequest @request -Method Get -Uri $operationUrl
        $state = $response.Content | ConvertFrom-Json
        if ($state.status -notin 'NotStarted', 'Running', 'Succeeded') {
            $message = $state.error | ConvertTo-Json -Compress -Depth 8
            throw "Fabric operation $operationId reported '$($state.status)': $message"
        }
    } until ($state.status -eq 'Succeeded')
    $response = Invoke-WebRequest @request -Method Get -Uri "$operationUrl/result"
} elseif ($response.StatusCode -ne 201) {
    throw "Unexpected Fabric response: HTTP $($response.StatusCode). Check the workspace before rerunning."
}

$model = $response.Content | ConvertFrom-Json
if (-not $model.id -or $model.type -ne 'SemanticModel' -or $model.workspaceId -ne $WorkspaceId.ToString()) {
    throw 'Fabric did not return a semantic model for the requested workspace. Check the workspace before rerunning.'
}
$model | Select-Object id, displayName, workspaceId
