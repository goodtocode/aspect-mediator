[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $PackagePath,

    [Parameter()]
    [string] $SymbolPackagePath,

    [Parameter(Mandatory)]
    [string[]] $ExpectedTargetFrameworks
)

$ErrorActionPreference = 'Stop'

function Resolve-SinglePackage {
    param([string] $Path, [string] $Description)

    if (Test-Path -LiteralPath $Path -PathType Container) {
        $matches = @(Get-ChildItem -LiteralPath $Path -Filter $Description)
        if ($matches.Count -ne 1) {
            throw "Expected one $Description package in '$Path', found $($matches.Count)."
        }
        return $matches[0].FullName
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "NuGet package not found: $Path"
    }
    return (Resolve-Path -LiteralPath $Path).Path
}

function Assert-LastExitCode {
    param([string] $Operation)
    if ($LASTEXITCODE -ne 0) {
        throw "$Operation failed with exit code $LASTEXITCODE."
    }
}

$packageFullPath = Resolve-SinglePackage -Path $PackagePath -Description '*.nupkg'
$symbolFullPath = $null
if (-not [string]::IsNullOrWhiteSpace($SymbolPackagePath)) {
    $symbolFullPath = Resolve-SinglePackage -Path $SymbolPackagePath -Description '*.snupkg'
}

$archive = [System.IO.Compression.ZipFile]::OpenRead($packageFullPath)
$packageId = $null
$packageVersion = $null
try {
    $entries = @($archive.Entries | Select-Object -ExpandProperty FullName)
    $nuspecEntry = $archive.Entries | Where-Object { $_.FullName.EndsWith('.nuspec') } | Select-Object -First 1
    if ($null -eq $nuspecEntry) {
        throw "Package '$packageFullPath' does not contain a .nuspec file."
    }

    $reader = [System.IO.StreamReader]::new($nuspecEntry.Open())
    try { [xml] $nuspec = $reader.ReadToEnd() }
    finally { $reader.Dispose() }

    $metadata = $nuspec.SelectSingleNode('/*[local-name()="package"]/*[local-name()="metadata"]')
    foreach ($elementName in @('id', 'version', 'authors', 'description', 'projectUrl', 'license', 'readme', 'icon', 'repository')) {
        $node = $metadata.SelectSingleNode("./*[local-name()='$elementName']")
        if ($null -eq $node -or [string]::IsNullOrWhiteSpace($node.InnerText + $node.GetAttribute('url'))) {
            throw "Package metadata is missing '$elementName'."
        }
    }

    $packageId = $metadata.SelectSingleNode("./*[local-name()='id']").InnerText
    $packageVersion = $metadata.SelectSingleNode("./*[local-name()='version']").InnerText
    $license = $metadata.SelectSingleNode("./*[local-name()='license']")
    if ($license.GetAttribute('type') -ne 'expression') {
        throw 'Package license must use a NuGet license expression.'
    }
    $repository = $metadata.SelectSingleNode("./*[local-name()='repository']")
    if ($repository.GetAttribute('type') -ne 'git' -or [string]::IsNullOrWhiteSpace($repository.GetAttribute('url'))) {
        throw 'Package repository metadata must identify the Git repository.'
    }

    foreach ($framework in $ExpectedTargetFrameworks) {
        $libraryPrefix = "lib/$framework/"
        if (-not ($entries | Where-Object { $_.StartsWith($libraryPrefix) -and $_.EndsWith('.dll') })) {
            throw "Package '$packageFullPath' does not contain a $framework assembly."
        }
        if (-not ($entries | Where-Object { $_.StartsWith($libraryPrefix) -and $_.EndsWith('.xml') })) {
            throw "Package '$packageFullPath' does not contain $framework XML API documentation."
        }
    }

    $frameworks = @(
        $entries |
            ForEach-Object { if ($_ -match '^lib/([^/]+)/[^/]+\.dll$') { $Matches[1] } } |
            Sort-Object -Unique
    )
    $unexpectedFrameworks = @($frameworks | Where-Object { $_ -notin $ExpectedTargetFrameworks })
    if ($unexpectedFrameworks.Count -gt 0) {
        throw "Package contains unexpected target frameworks: $($unexpectedFrameworks -join ', ')."
    }
}
finally {
    $archive.Dispose()
}

if ($null -ne $symbolFullPath) {
    $symbols = [System.IO.Compression.ZipFile]::OpenRead($symbolFullPath)
    try {
        if (-not ($symbols.Entries | Where-Object { $_.FullName.EndsWith('.pdb') })) {
            throw "Symbol package '$symbolFullPath' does not contain a portable PDB."
        }
    }
    finally { $symbols.Dispose() }
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$validationRoot = Join-Path $repoRoot '.artifacts\package-validation'
$consumerRoot = Join-Path $validationRoot ([Guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Force -Path $consumerRoot | Out-Null
    $packageDirectory = Split-Path -Parent $packageFullPath
    @"
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="local" value="$([Security.SecurityElement]::Escape($packageDirectory))" />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
  </packageSources>
</configuration>
"@ | Set-Content -LiteralPath (Join-Path $consumerRoot 'NuGet.config') -Encoding utf8NoBOM

    foreach ($framework in $ExpectedTargetFrameworks) {
        $projectDirectory = Join-Path $consumerRoot "consumer-$framework"
        New-Item -ItemType Directory -Force -Path $projectDirectory | Out-Null
        @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>$framework</TargetFramework>
    <Nullable>enable</Nullable>
    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="$packageId" Version="$packageVersion" />
  </ItemGroup>
</Project>
"@ | Set-Content -LiteralPath (Join-Path $projectDirectory 'Consumer.csproj') -Encoding utf8NoBOM
        @"
namespace PackageConsumer;

public static class Marker
{
    public static string AssemblyName => typeof(Marker).Assembly.FullName ?? string.Empty;
}
"@ | Set-Content -LiteralPath (Join-Path $projectDirectory 'Consumer.cs') -Encoding utf8NoBOM

        & dotnet restore (Join-Path $projectDirectory 'Consumer.csproj') --configfile (Join-Path $consumerRoot 'NuGet.config') --force-evaluate
        Assert-LastExitCode "Consumer restore for $framework"
        & dotnet build (Join-Path $projectDirectory 'Consumer.csproj') --configuration Release --no-restore --warnaserror
        Assert-LastExitCode "Consumer build for $framework"
    }
}
finally {
    if (Test-Path -LiteralPath $consumerRoot) {
        Remove-Item -LiteralPath $consumerRoot -Recurse -Force
    }
}

Write-Host "Validated package metadata, symbols, and real consumers for: $($ExpectedTargetFrameworks -join ', ')."
