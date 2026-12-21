$ErrorActionPreference = 'Stop'
$root = [IO.Directory]::CreateTempSubdirectory('redaction-release-').FullName
$packages = Join-Path $root 'packages'
$project = Join-Path $root 'src/KeelMatrix.Redaction/KeelMatrix.Redaction.csproj'
$validator = Join-Path $root 'build/Validate-ReleaseContract.ps1'
$changelog = Join-Path $root 'CHANGELOG.md'
$entry = "## [1.2.3] - 2024-02-29`n`n### Fixed`n`n- Mask URL tokens."
$cases = 0

function Assert-Rejected([string]$Case, [string]$Reason, [string]$Tag = 'v1.2.3') {
    try { & $validator -PackagePath $packages -Tag $Tag | Out-Null }
    catch {
        if ($_.Exception.Message -notlike "*$Reason*") { throw }
        $script:cases++
        return
    }
    throw "Release validation accepted $Case."
}

function New-TestPackage(
    [string]$Extension,
    [string]$Id = 'KeelMatrix.Redaction',
    [string]$Version = '1.2.3',
    [int]$NuspecCount = 1
) {
    $file = Join-Path $packages "KeelMatrix.Redaction.1.2.3.$Extension"
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    $archive = [IO.Compression.ZipFile]::Open($file, 'Create')
    try {
        for ($i = 0; $i -lt $NuspecCount; $i++) {
            $writer = [IO.StreamWriter]::new($archive.CreateEntry('KeelMatrix.Redaction.nuspec').Open())
            try {
                $writer.Write("<package><metadata><id>$Id</id><version>$Version</version></metadata></package>")
            }
            finally { $writer.Dispose() }
        }
    }
    finally { $archive.Dispose() }
}

try {
    New-Item -ItemType Directory -Path $packages, (Split-Path $project), (Split-Path $validator) | Out-Null
    Copy-Item -LiteralPath "$PSScriptRoot/Validate-ReleaseContract.ps1" -Destination $validator
    Set-Content "$root/Directory.Build.props" '<Project><PropertyGroup><Version>1.2.3</Version><PackageVersion>$(Version)</PackageVersion></PropertyGroup></Project>'
    Set-Content $project '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net8.0</TargetFramework></PropertyGroup></Project>'
    Set-Content $changelog "## [Unreleased]`n`n$entry`n`n## [1.2.2] - 2024-01-01`n- Previous release."
    New-TestPackage nupkg
    New-TestPackage snupkg

    if ((& $validator -PackagePath $packages -Tag v1.2.3) -cne '1.2.3') { throw 'Matching tag failed.' }
    if ((& $validator -PackagePath $packages) -cne '1.2.3') { throw 'Branch validation failed.' }
    foreach ($tag in '', 'v1.2.4', 'V1.2.3', '1.2.3', 'v01.2.3', 'v1.2.3-rc.1', "v1.2.3`u{200B}") {
        Assert-Rejected "tag '$tag'" 'Expected release tag' $tag
    }

    $props = Get-Content -Raw "$root/Directory.Build.props"
    foreach ($declaration in '', '<Version>1.2.3</Version><Version>1.2.3</Version>', '<Version>1.2.03</Version>') {
        Set-Content "$root/Directory.Build.props" $props.Replace('<Version>1.2.3</Version>', $declaration)
        Assert-Rejected "source declaration '$declaration'" 'Directory.Build.props'
    }
    Set-Content "$root/Directory.Build.props" $props

    $invalidEntries = @{
        'missing version' = $entry.Replace('1.2.3', '1.2.30')
        'duplicate' = "$entry`n$entry"
        'conflicting duplicate' = "$entry`n## [1.2.3] - Planned"
        'nested under Unreleased' = "## [Unreleased]`n#$entry"
        'missing date' = $entry.Replace(' - 2024-02-29', '')
        'invalid leap day' = $entry.Replace('2024-02-29', '2023-02-29')
        'non-ISO date' = $entry.Replace('2024-02-29', '02/29/2024')
        'planned' = $entry.Replace('2024-02-29', 'Planned')
        'no notes' = "## [1.2.3] - 2024-02-29`n## [1.2.2] - 2024-01-01`n- Older notes."
    }
    foreach ($case in $invalidEntries.Keys) {
        Set-Content $changelog $invalidEntries[$case]
        Assert-Rejected $case 'CHANGELOG.md'
    }
    foreach ($marker in 'Unreleased', 'Planned', 'TBD', 'Not yet published', 'Coming soon', 'Draft', 'Not yet released') {
        Set-Content $changelog "$entry`n- $marker"
        Assert-Rejected $marker 'CHANGELOG.md'
    }
    Set-Content $changelog $entry

    $original = Get-Content -Raw $project
    foreach ($override in '<Version>1.2.4</Version>', '<PackageVersion>1.2.4</PackageVersion>', '<PackageId>Other</PackageId>') {
        Set-Content $project $original.Replace('</PropertyGroup>', "$override</PropertyGroup>")
        Assert-Rejected $override 'Release project to produce'
    }
    Set-Content $project $original

    foreach ($extension in 'nupkg', 'snupkg') {
        New-TestPackage $extension -Version 1.2.4
        Assert-Rejected "$extension version mismatch" 'nuspec identity'
        New-TestPackage $extension -Id Other
        Assert-Rejected "$extension ID mismatch" 'nuspec identity'
        New-TestPackage $extension -Id 'KeelMatrix.Redaction</id><id>KeelMatrix.Redaction'
        Assert-Rejected "$extension duplicate ID" 'nuspec identity'
        New-TestPackage $extension -Version '1.2.3</version><version>1.2.3'
        Assert-Rejected "$extension duplicate version" 'nuspec identity'
        New-TestPackage $extension -NuspecCount 0
        Assert-Rejected "$extension missing nuspec" 'Expected one root'
        New-TestPackage $extension -NuspecCount 2
        Assert-Rejected "$extension duplicate nuspec" 'Expected one root'
        New-TestPackage $extension
    }

    $extra = Join-Path $packages 'Other.1.2.3.nupkg'
    New-Item -ItemType File -Path $extra | Out-Null
    Assert-Rejected 'extra package' 'exactly one package'
    Remove-Item -LiteralPath $extra
    $symbols = Join-Path $packages 'KeelMatrix.Redaction.1.2.3.snupkg'
    Rename-Item -LiteralPath $symbols -NewName 'KeelMatrix.Redaction.1.2.4.snupkg'
    Assert-Rejected 'wrong symbols filename' 'Missing release artifact'
    Remove-Item -LiteralPath "$packages/KeelMatrix.Redaction.1.2.4.snupkg"
    Assert-Rejected 'missing symbols' 'exactly one package'
    Write-Host "Release contract passed for branch, tag and $cases rejection cases."
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}
