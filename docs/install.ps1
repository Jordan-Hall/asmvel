# Asmvel Official Windows Installer (PowerShell)
# Usage: irm https://jordan-hall.github.io/asmvel/install.ps1 | iex
$ErrorActionPreference = "Stop"

$Repo = "Jordan-Hall/asmvel"
$InstallDir = if ($env:ASMVEL_HOME) { $env:ASMVEL_HOME } else { Join-Path $env:USERPROFILE ".asmvel" }
$BinDir = Join-Path $InstallDir "bin"
$Arch = if ([Environment]::Is64BitOperatingSystem) { "x86_64" } else { "x86" }
$Asset = "anvil-windows-$Arch.zip"
$Url = "https://github.com/$Repo/releases/latest/download/$Asset"

Write-Host ""
Write-Host "  Asmvel Installer — windows-$Arch" -ForegroundColor Red
Write-Host "  Destination: $InstallDir"
Write-Host ""

New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
$TmpZip = Join-Path $env:TEMP $Asset

try {
    Write-Host "  -> Downloading $Asset from GitHub Releases..."
    Invoke-WebRequest -Uri $Url -OutFile $TmpZip -UseBasicParsing
    Expand-Archive -Path $TmpZip -DestinationPath $InstallDir -Force
    Remove-Item -Force $TmpZip -ErrorAction SilentlyContinue
} catch {
    Write-Host "  -> Prebuilt release unavailable; cloning framework & building native anvil.exe..."
    $FwDir = Join-Path $InstallDir "framework"
    if (Test-Path (Join-Path $FwDir ".git")) {
        git -C $FwDir pull --ff-only
    } else {
        git clone --depth 1 "https://github.com/$Repo.git" $FwDir
    }
    $Src = Join-Path $FwDir "tools\anvil\anvil_portable.c"
    $Out = Join-Path $BinDir "anvil.exe"
    if (Get-Command gcc -ErrorAction SilentlyContinue) {
        & gcc -O2 $Src -o $Out
    } elseif (Get-Command clang -ErrorAction SilentlyContinue) {
        & clang -O2 $Src -o $Out
    } elseif (Get-Command cl -ErrorAction SilentlyContinue) {
        & cl /O2 /Fe:$Out $Src
    } else {
        throw "No C compiler (gcc/clang/cl) found to bootstrap anvil.exe."
    }
    Copy-Item -Recurse -Force (Join-Path $FwDir "packages") (Join-Path $InstallDir "packages")
    Copy-Item -Recurse -Force (Join-Path $FwDir "skills") (Join-Path $InstallDir "skills")
}

# Add to User PATH if not already present
$UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
if (-not ($UserPath -split ";" | Where-Object { $_ -eq $BinDir })) {
    [Environment]::SetEnvironmentVariable("Path", "$BinDir;$UserPath", "User")
    $env:Path = "$BinDir;$env:Path"
}

Write-Host ""
Write-Host "  Installed: $(Join-Path $BinDir 'anvil.exe')" -ForegroundColor Green
Write-Host "  Run: anvil --help  |  anvil target:list  |  anvil skill:install"
Write-Host ""
