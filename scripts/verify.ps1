<#
.SYNOPSIS
    Runs locally what CI runs, in the same order.

.DESCRIPTION
    One command answers whether a change is ready. Running the same steps CI
    runs, in the same order, means a green local run and a red pipeline stop
    disagreeing about what "ready" means.

    Suites run through dotnet run rather than dotnet test. xUnit v3 builds each
    test project as an executable on Microsoft.Testing.Platform, and on the
    .NET 10 SDK dotnet test reports zero tests for these projects while the
    executables themselves discover and run everything. Launching them directly
    is xUnit v3's own documented path and it reports honestly.

.PARAMETER SkipIntegration
    Skips the integration step. The mutation run executes the same suite, so a
    run without Docker needs -SkipMutation as well.

.PARAMETER SkipMutation
    Skips the mutation run, which is the slowest step by a wide margin. CI
    leaves it out of the pull request checks too, and runs it on main. It needs
    Docker, because it runs the integration suite against the mutants.

.EXAMPLE
    .\scripts\verify.ps1
    .\scripts\verify.ps1 -SkipMutation
    .\scripts\verify.ps1 -SkipIntegration -SkipMutation  # without Docker
#>
[CmdletBinding()]
param(
    [switch]$SkipIntegration,
    [switch]$SkipMutation
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot

$configuration = 'Release'

$fastSuites = @(
    'tests/Domain.Tests/Domain.Tests.csproj',
    'tests/Application.Tests/Application.Tests.csproj',
    'tests/Architecture.Tests/Architecture.Tests.csproj',
    'tests/Analyzer.Tests/Analyzer.Tests.csproj',
    'tests/Web.Tests/Web.Tests.csproj'
)

$integrationSuites = @(
    'tests/Integration.Tests/Integration.Tests.csproj'
)

# The text check is a bash script shared with every standards repository.
# Windows carries no bash of its own, but Git for Windows ships one beside
# git.exe, and a checkout implies git. Elsewhere, or failing that, the path.
function Resolve-Bash {
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $git = Get-Command git -ErrorAction SilentlyContinue
        if ($git) {
            $gitBash = Join-Path (Split-Path -Parent (Split-Path -Parent $git.Source)) 'bin/bash.exe'
            if (Test-Path $gitBash) {
                return $gitBash
            }
        }
    }
    $bash = Get-Command bash -ErrorAction SilentlyContinue
    if ($bash) {
        return $bash.Source
    }
    Write-Host 'FAILED: text characters needs bash. Install Git for Windows, which ships it.' -ForegroundColor Red
    Pop-Location
    exit 1
}

function Invoke-Step {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][scriptblock]$Action
    )

    Write-Host ''
    Write-Host "==> $Name" -ForegroundColor Cyan
    & $Action
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAILED: $Name" -ForegroundColor Red
        Pop-Location
        exit $LASTEXITCODE
    }
}

try {
    # The build carries the lint: warnings are errors, code style is enforced
    # during compilation, and the literal analyzer runs as part of it.
    Invoke-Step 'restore' { dotnet restore }
    Invoke-Step 'build' { dotnet build --configuration $configuration --no-restore }
    $bash = Resolve-Bash
    Invoke-Step 'text characters' { & $bash scripts/check-text-characters.sh . }

    foreach ($suite in $fastSuites) {
        Invoke-Step "test $suite" {
            dotnet run --project $suite --configuration $configuration --no-build
        }
    }

    if (-not $SkipIntegration) {
        foreach ($suite in $integrationSuites) {
            Invoke-Step "integration $suite" {
                dotnet run --project $suite --configuration $configuration --no-build
            }
        }
    }
    else {
        Write-Host ''
        Write-Host '==> integration skipped' -ForegroundColor Yellow
    }

    if (-not $SkipMutation) {
        # The mutation engine comes from the tool manifest rather than the
        # machine, so a clean checkout has to restore it before the command
        # exists at all.
        Invoke-Step 'restore tools' { dotnet tool restore }
        Invoke-Step 'mutation' { dotnet stryker }
    }
    else {
        Write-Host ''
        Write-Host '==> mutation skipped' -ForegroundColor Yellow
    }

    Write-Host ''
    Write-Host 'All checks passed.' -ForegroundColor Green
}
finally {
    Pop-Location
}
