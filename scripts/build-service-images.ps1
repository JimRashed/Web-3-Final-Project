#Requires -Version 7.4
[CmdletBinding()]
param(
    [string] $Docker = 'docker'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$repo = Split-Path $PSScriptRoot
$services = 'Identity', 'Statistics', 'QuestionBank', 'Lobby', 'Gameplay', 'Notification'
$dockerfile = Join-Path $repo 'infra/containers/api.Dockerfile'

# The tag describes the committed service source. Keep local edits out of these builds.
if (git -C $repo status --porcelain --untracked-files=all -- src) {
    throw 'Commit or set aside service source changes before building commit-tagged images.'
}
$revision = git -C $repo rev-parse HEAD
if ((& $Docker info --format '{{.OSType}}') -ne 'linux') {
    throw 'Start Docker in Linux container mode before building the API images.'
}

$staging = [IO.Directory]::CreateTempSubdirectory('quizarena-images-').FullName
try {
    foreach ($service in $services) {
        $api = "QuizArena.$service.Api"
        $project = Join-Path $repo "src/$api/$api.csproj"
        $publish = Join-Path $staging $api
        $image = "quizarena/$($service.ToLowerInvariant()):$revision"

        dotnet publish $project -c Release -r linux-x64 --self-contained false -o $publish

        # Stage only the publish output and omit configuration for other environments.
        Get-ChildItem -LiteralPath $publish -Filter 'appsettings.*.json' -File |
            Remove-Item
        $settings = Get-Content -LiteralPath (Join-Path $publish 'appsettings.json') -Raw | ConvertFrom-Json
        $connections = $settings.ConnectionStrings.PSObject.Properties |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string] $_.Value) }
        if ($connections -or $settings.Authentication.MachineClientSecret) {
            throw "$api publish output contains a connection string or machine client secret."
        }
        if (Get-ChildItem -LiteralPath $publish -Recurse -Force -File |
            Where-Object { $_.Name -like '.env*' -or $_.Name -eq 'secrets.json' }) {
            throw "$api publish output contains a local environment or secrets file."
        }

        & $Docker build --platform linux/amd64 --file $dockerfile --tag $image `
            --label "org.opencontainers.image.revision=$revision" --build-arg "API_DLL=$api.dll" $publish
    }
}
finally {
    $tempRoot = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath()))
    if ([IO.Path]::GetDirectoryName($staging) -eq $tempRoot) {
        Remove-Item -LiteralPath $staging -Recurse -Force
    }
}
