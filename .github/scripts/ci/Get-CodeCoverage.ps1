[CmdletBinding()]
param(
    [string] $TestProjectFilter = '*.Tests.csproj',
    [string] $Configuration = 'Release',
    [string] $TestRootPath = '',
    [string[]] $TargetFrameworks = @('net8.0', 'net10.0', 'net11.0'),
    [double] $MinimumLineCoverage = 80
)

$ErrorActionPreference = 'Stop'

function Resolve-TestRootPath {
    param([System.IO.DirectoryInfo] $ScriptDirectory, [string] $OverridePath)

    if (-not [string]::IsNullOrWhiteSpace($OverridePath)) {
        return (Resolve-Path -LiteralPath $OverridePath).Path
    }

    $current = $ScriptDirectory
    while ($null -ne $current) {
        $candidate = Join-Path $current.FullName 'src'
        if (Test-Path -LiteralPath $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
        $current = $current.Parent
    }
    return $ScriptDirectory.FullName
}

function Assert-LastExitCode {
    param([string] $Operation)
    if ($LASTEXITCODE -ne 0) {
        throw "$Operation failed with exit code $LASTEXITCODE."
    }
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$toolManifest = Join-Path $repoRoot '.config\dotnet-tools.json'
$testRootPath = Resolve-TestRootPath -ScriptDirectory (Get-Item -LiteralPath $PSScriptRoot) -OverridePath $TestRootPath
$reportOutputPath = Join-Path $testRootPath ("TestResults\Reports\{0}" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))

Push-Location $repoRoot
try {
    & dotnet tool restore
    Assert-LastExitCode 'Restore coverage tools'
}
finally {
    Pop-Location
}

$testProjects = @(Get-ChildItem -LiteralPath $testRootPath -Filter $TestProjectFilter -Recurse -File)
if ($testProjects.Count -eq 0) {
    throw "No test projects matched '$TestProjectFilter' under '$testRootPath'."
}

Get-ChildItem -LiteralPath $testRootPath -Filter '*.coverage' -Recurse -File | Remove-Item -Force
New-Item -ItemType Directory -Force -Path $reportOutputPath | Out-Null

foreach ($project in $testProjects) {
    & dotnet build $project.FullName --configuration $Configuration
    Assert-LastExitCode "Build $($project.Name)"

    Push-Location $project.DirectoryName
    try {
        foreach ($framework in $TargetFrameworks) {
            & dotnet run --framework $framework --configuration $Configuration --no-build -- --coverage
            Assert-LastExitCode "Coverage tests for $($project.Name) on $framework"
        }
    }
    finally {
        Pop-Location
    }
}

$coverageFiles = @(Get-ChildItem -LiteralPath $testRootPath -Filter '*.coverage' -Recurse -File)
if ($coverageFiles.Count -eq 0) {
    throw 'No .coverage files were generated.'
}

$coverageXmlFiles = @()
foreach ($coverageFile in $coverageFiles) {
    $xmlFile = $coverageFile.FullName -replace '\.coverage$', '.cobertura.xml'
    Push-Location $repoRoot; try { & dotnet tool run dotnet-coverage -- merge $coverageFile.FullName --output $xmlFile --output-format cobertura
    } finally { Pop-Location }; Assert-LastExitCode "Convert $($coverageFile.Name)"
    if (-not (Test-Path -LiteralPath $xmlFile)) {
        throw "Coverage conversion did not create '$xmlFile'."
    }
    $coverageXmlFiles += $xmlFile
}

Push-Location $repoRoot
try {
    $reports = $coverageXmlFiles -join ';'
    & dotnet tool run reportgenerator -- "-reports:$reports" "-targetdir:$reportOutputPath" "-reporttypes:Html;TextSummary"
    Assert-LastExitCode 'Generate coverage report'
}
finally {
    Pop-Location
}

$summaryPath = Join-Path $reportOutputPath 'Summary.txt'
if (-not (Test-Path -LiteralPath $summaryPath)) {
    throw 'Coverage report generation did not create Summary.txt.'
}
$summary = Get-Content -LiteralPath $summaryPath -Raw
$lineCoverageMatch = [regex]::Match($summary, 'Line coverage:\s*([0-9]+(?:\.[0-9]+)?)%')
if (-not $lineCoverageMatch.Success) {
    throw 'Coverage summary did not contain line coverage.'
}
$lineCoverage = [double] $lineCoverageMatch.Groups[1].Value
if ($lineCoverage -lt $MinimumLineCoverage) {
    throw "Line coverage $lineCoverage% is below the required $MinimumLineCoverage%."
}

Write-Host "Code coverage: $lineCoverage%. Report: $reportOutputPath"
