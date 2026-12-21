[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$PackagePath,
    [string]$Tag
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$project = Join-Path $root 'src/KeelMatrix.Redaction/KeelMatrix.Redaction.csproj'
$props = [xml](Get-Content -Raw -LiteralPath "$root/Directory.Build.props")
$versions = $props.SelectNodes('/Project/PropertyGroup/Version')
if ($versions.Count -ne 1 -or $versions[0].InnerText -cnotmatch '\A(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}\z') {
    throw 'Directory.Build.props must declare one stable X.Y.Z version.'
}
$version = $versions[0].InnerText
if ($PSBoundParameters.ContainsKey('Tag') -and !"v$version".Equals($Tag)) {
    throw "Expected release tag v$version, got '$Tag'."
}

# Only a top-level release section counts. Do not borrow notes from the next version.
$target = [regex]::Escape($version)
$found = $false
$inRelease = $false
$notes = foreach ($line in Get-Content -LiteralPath "$root/CHANGELOG.md") {
    if ($line -match '^\s*#{1,6}\s+\[?v?' + $target + '(?![0-9.])') {
        $date = [datetime]::MinValue
        if ($found -or $line -cnotmatch "^## \[$target\] - ([0-9]{4}-[0-9]{2}-[0-9]{2})$" -or
            ![datetime]::TryParseExact($Matches[1], 'yyyy-MM-dd', [cultureinfo]::InvariantCulture, 'None', [ref]$date)) {
            throw "CHANGELOG.md must have exactly one dated heading for $version."
        }
        $found = $true
        $inRelease = $true
    }
    elseif ($line -match '^\s*#{1,2}\s') { $inRelease = $false }
    elseif ($inRelease) { $line }
}
if (!$found -or !($notes -match '^[-*] +\S') -or
    ($notes -join "`n") -match '\b(planned|unreleased|unpublished|draft|not\s+(yet\s+)?(published|released)|TBD|coming\s+soon)\b') {
    throw "CHANGELOG.md must contain finalized release notes for $version."
}

# Evaluate the shipping project without passing any version overrides.
$result = dotnet msbuild $project -nologo -p:Configuration=Release -getProperty:Version,PackageVersion,PackageId
if ($LASTEXITCODE -ne 0) { throw 'Could not evaluate the Release project.' }
$properties = ($result | ConvertFrom-Json).Properties
if (!$version.Equals($properties.Version) -or !$version.Equals($properties.PackageVersion) -or
    !'KeelMatrix.Redaction'.Equals($properties.PackageId)) {
    throw "Expected the Release project to produce KeelMatrix.Redaction $version."
}

# Check both files that the publish job will receive, including their embedded identities.
$packageId = $properties.PackageId
$files = @(Get-ChildItem -LiteralPath $PackagePath -Force)
if ($files.Count -ne 2) { throw 'Expected exactly one package and one symbols file.' }
foreach ($extension in 'nupkg', 'snupkg') {
    $name = "$packageId.$version.$extension"
    if (!$files.Name.Contains($name)) { throw "Missing release artifact $name." }
    $archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $PackagePath $name))
    try {
        $entries = @($archive.Entries | Where-Object { $_.FullName -like '*.nuspec' })
        if ($entries.Count -ne 1 -or !$entries[0].FullName.Equals("$packageId.nuspec")) {
            throw "Expected one root $packageId.nuspec in $name."
        }
        $stream = $entries[0].Open()
        try {
            $nuspec = [xml]::new()
            $nuspec.Load($stream)
        }
        finally { $stream.Dispose() }
        $metadata = $nuspec.SelectNodes("/*[local-name()='package']/*[local-name()='metadata']")
        if ($metadata.Count -ne 1) { throw "Expected one nuspec metadata element in $name." }
        $ids = $metadata[0].SelectNodes("./*[local-name()='id']")
        $versions = $metadata[0].SelectNodes("./*[local-name()='version']")
        if ($ids.Count -ne 1 -or !$packageId.Equals($ids[0].InnerText) -or
            $versions.Count -ne 1 -or !$version.Equals($versions[0].InnerText)) {
            throw "Expected nuspec identity $packageId $version in $name."
        }
    }
    finally { $archive.Dispose() }
}

$version
