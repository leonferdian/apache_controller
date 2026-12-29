param(
    [string]$Version = "1.0.0"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($Version -notmatch '^\d+\.\d+\.\d+$') {
    throw "Version must be in major.minor.patch format (e.g. 1.0.0). Got: $Version"
}

$root = $PSScriptRoot
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $csc)) {
    throw ".NET Framework 4.x C# compiler not found at: $csc"
}

$appPng = Join-Path $root "assets\app.png"
$appIco = Join-Path $root "assets\app.ico"
$convertScript = Join-Path $root "scripts\Convert-PngToIco.ps1"

if (-not (Test-Path -LiteralPath $appIco)) {
    if (Test-Path -LiteralPath $appPng) {
        Write-Host "Generating assets\app.ico from assets\app.png..."
        & $convertScript -InputPath $appPng -OutputPngPath $appPng -OutputIcoPath $appIco -TrimWhiteMargin $false
    } else {
        throw "Application icon not found at: $appIco"
    }
}

$buildDir    = Join-Path $root "build"
$stagingDir  = Join-Path $buildDir "staging"
$portableDir = Join-Path $buildDir "portable"
$distDir     = Join-Path $root "dist"

foreach ($dir in @($stagingDir, $portableDir, $distDir)) {
    if (Test-Path -LiteralPath $dir) {
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}

# Generate shared VersionInfo.cs
$versionInfoPath = Join-Path $buildDir "VersionInfo.cs"
$versionInfoCode = @"
using System.Reflection;

[assembly: AssemblyVersion("$Version.0")]
[assembly: AssemblyFileVersion("$Version.0")]
"@
[System.IO.File]::WriteAllText($versionInfoPath, $versionInfoCode, (New-Object System.Text.UTF8Encoding($false)))

function Invoke-Csc {
    param([string[]]$Arguments)
    & $csc @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "csc.exe failed with exit code $LASTEXITCODE"
    }
}

# 1. Compile native launcher (ApacheMonitor.exe)
$launcherSrc = Join-Path $root "src\ApacheMonitorLauncher.cs"
$launcherOut = Join-Path $stagingDir "ApacheMonitor.exe"
Write-Host "Compiling ApacheMonitor.exe..."
Invoke-Csc @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/platform:anycpu",
    "/utf8output",
    "/win32icon:$appIco",
    "/r:System.Windows.Forms.dll",
    "/out:$launcherOut",
    $launcherSrc,
    $versionInfoPath
)

# 2. Compile dark-mode uninstaller (Uninstall.exe)
$uninstSrc = Join-Path $root "src\Uninstaller.cs"
$uninstOut = Join-Path $stagingDir "Uninstall.exe"
Write-Host "Compiling Uninstall.exe..."
Invoke-Csc @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/platform:anycpu",
    "/utf8output",
    "/win32icon:$appIco",
    "/r:System.Windows.Forms.dll",
    "/r:System.Drawing.dll",
    "/r:System.Management.dll",
    "/out:$uninstOut",
    $uninstSrc,
    $versionInfoPath
)

# 3. Copy application files into staging
$appFiles = @(
    @{ Src = (Join-Path $root "ApacheMonitor.ps1"); Dest = "ApacheMonitor.ps1" },
    @{ Src = (Join-Path $root "ApacheControl.vbs"); Dest = "ApacheControl.vbs" },
    @{ Src = $appIco;                               Dest = "app.ico" },
    @{ Src = (Join-Path $root "LICENSE");           Dest = "LICENSE" },
    @{ Src = (Join-Path $root "README.md");         Dest = "README.md" }
)
foreach ($item in $appFiles) {
    Copy-Item -LiteralPath $item.Src -Destination (Join-Path $stagingDir $item.Dest) -Force
}

# 4. Create embedded payload.zip
Add-Type -AssemblyName System.IO.Compression.FileSystem
$payloadZip = Join-Path $buildDir "payload.zip"
if (Test-Path -LiteralPath $payloadZip) {
    Remove-Item -LiteralPath $payloadZip -Force
}
Write-Host "Creating payload.zip..."
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $stagingDir,
    $payloadZip,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false
)

# 5. Compile native dark-mode setup installer
$installerSrc = Join-Path $root "src\Installer.cs"
$setupOut = Join-Path $distDir "XAMPPApacheMonitor-Setup-$Version.exe"
Write-Host "Compiling XAMPPApacheMonitor-Setup-$Version.exe..."
Invoke-Csc @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/platform:anycpu",
    "/utf8output",
    "/win32icon:$appIco",
    "/resource:$payloadZip,payload.zip",
    "/r:System.Windows.Forms.dll",
    "/r:System.Drawing.dll",
    "/r:System.IO.Compression.dll",
    "/r:System.IO.Compression.FileSystem.dll",
    "/r:System.Management.dll",
    "/out:$setupOut",
    $installerSrc,
    $versionInfoPath
)

# 6. Create Portable ZIP (excludes Uninstall.exe)
Copy-Item -LiteralPath $launcherOut -Destination (Join-Path $portableDir "ApacheMonitor.exe") -Force
foreach ($item in $appFiles) {
    Copy-Item -LiteralPath $item.Src -Destination (Join-Path $portableDir $item.Dest) -Force
}
$portableZip = Join-Path $distDir "XAMPPApacheMonitor-Portable-$Version.zip"
Write-Host "Creating XAMPPApacheMonitor-Portable-$Version.zip..."
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $portableDir,
    $portableZip,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false
)

# Summary
Write-Host ""
Write-Host "Build completed successfully (v$Version):" -ForegroundColor Green
foreach ($artifact in @($setupOut, $portableZip)) {
    $fi = Get-Item -LiteralPath $artifact
    $sizeKb = [Math]::Round($fi.Length / 1KB, 1)
    $hash = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash
    Write-Host "  File   : $($fi.FullName)"
    Write-Host "  Size   : $sizeKb KB ($($fi.Length) bytes)"
    Write-Host "  SHA256 : $hash"
    Write-Host ""
}
