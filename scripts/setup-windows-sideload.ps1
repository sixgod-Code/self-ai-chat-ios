<#
.SYNOPSIS
    One-click Windows sideload environment setup for Self AI Chat iOS.
    Installs:
      1. Official Apple Mobile Device Support USB driver (extracted cleanly from iTunes64Setup.exe, without full iTunes bloat)
      2. Official latest iloader (https://github.com/nab138/iloader) for direct IPA install & 7-day refresh

.NOTES
    Windows PowerShell 5.1 compatible. No personal credentials or private endpoints are included.
#>

[CmdletBinding()]
param(
    [switch]$SkipDriver,
    [switch]$SkipIloader,
    [switch]$LaunchAfterInstall
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$workDir = Join-Path $env:TEMP 'self-ai-chat-ios-setup'
New-Item -ItemType Directory -Path $workDir -Force | Out-Null

function Write-Step {
    param([string]$Message)
    Write-Host "`n==> $Message" -ForegroundColor Cyan
}

# 1. Apple Mobile Device Support (official USB driver only, no full iTunes)
if (-not $SkipDriver) {
    Write-Step 'Checking Apple Mobile Device Service...'
    $amds = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue

    if ($amds) {
        Write-Host "Found existing service: $($amds.DisplayName) (Status: $($amds.Status))" -ForegroundColor Green
        if ($amds.Status -ne 'Running') {
            Write-Host 'Starting Apple Mobile Device Service (requires elevation if not admin)...'
            Start-Process -FilePath 'sc.exe' -ArgumentList 'start "Apple Mobile Device Service"' -Verb RunAs -Wait
        }
    } else {
        Write-Host 'Apple Mobile Device Service not found. Downloading official Apple desktop installer to extract USB driver...' -ForegroundColor Yellow
        $itunesExe = Join-Path $workDir 'iTunes64Setup.exe'
        $extractDir = Join-Path $workDir 'itunes-extracted'

        if (-not (Test-Path $itunesExe)) {
            Invoke-WebRequest -Uri 'https://www.apple.com/itunes/download/win64' -OutFile $itunesExe -UseBasicParsing
        }

        if (Test-Path $extractDir) {
            Remove-Item -Path $extractDir -Recurse -Force
        }
        New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

        # Prefer 7-Zip if available; otherwise fall back to tar (built into Windows 10/11)
        $sevenZip = @(
            'C:\Program Files\7-Zip\7z.exe',
            'C:\Program Files (x86)\7-Zip\7z.exe'
        ) | Where-Object { Test-Path $_ } | Select-Object -First 1

        if ($sevenZip) {
            & $sevenZip x $itunesExe "-o$extractDir" 'AppleMobileDeviceSupport64.msi' -y | Out-Null
        } else {
            & tar.exe -xf $itunesExe -C $extractDir 'AppleMobileDeviceSupport64.msi' 2>$null
        }

        $msiPath = Join-Path $extractDir 'AppleMobileDeviceSupport64.msi'
        if (-not (Test-Path $msiPath)) {
            throw "Failed to extract AppleMobileDeviceSupport64.msi. Please install 7-Zip or run the official desktop iTunes installer manually from https://www.apple.com/itunes/download/win64"
        }

        Write-Host 'Installing AppleMobileDeviceSupport64.msi (please approve the UAC prompt)...' -ForegroundColor Yellow
        $proc = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$msiPath`" /qb" -Verb RunAs -Wait -PassThru
        if ($proc.ExitCode -ne 0) {
            throw "AppleMobileDeviceSupport64.msi exited with code $($proc.ExitCode)"
        }

        $amds = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
        if (-not $amds -or $amds.Status -ne 'Running') {
            throw 'Apple Mobile Device Service did not start properly after installation.'
        }
        Write-Host 'Apple Mobile Device Service installed and running.' -ForegroundColor Green
    }
}

# 2. Install latest official iloader (per-user NSIS installer)
$iloaderExePath = Join-Path $env:LOCALAPPDATA 'iloader\iloader.exe'
if (-not $SkipIloader) {
    Write-Step 'Checking latest official iloader release...'
    $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/nab138/iloader/releases/latest' -Headers @{ 'User-Agent' = 'self-ai-chat-ios-setup' }
    $nsisAsset = $release.assets | Where-Object { $_.name -eq 'iloader-windows-x64.exe' } | Select-Object -First 1
    if (-not $nsisAsset) {
        throw "Could not locate iloader-windows-x64.exe in release $($release.tag_name)"
    }

    $installerPath = Join-Path $workDir "iloader-$($release.tag_name)-windows-x64.exe"
    Write-Host "Downloading iloader $($release.tag_name)..."
    Invoke-WebRequest -Uri $nsisAsset.browser_download_url -OutFile $installerPath -UseBasicParsing

    Write-Host 'Installing iloader silently for current user...'
    $proc = Start-Process -FilePath $installerPath -ArgumentList '/S' -Wait -PassThru
    if ($proc.ExitCode -ne 0) {
        throw "iloader installer exited with code $($proc.ExitCode)"
    }

    if (-not (Test-Path $iloaderExePath)) {
        throw "Expected iloader binary at $iloaderExePath was not found."
    }
    Write-Host "iloader $($release.tag_name) installed at: $iloaderExePath" -ForegroundColor Green
}

Write-Step 'Done! Next steps:'
Write-Host '  1. Connect your iPhone via USB and tap "Trust This Computer".'
Write-Host '  2. Open iloader, sign in with your Apple ID, and install SelfAiChat-iOS-*.ipa.'
Write-Host '  3. On iPhone: Settings -> General -> VPN & Device Management -> Trust certificate.'
Write-Host '  4. On iPhone: Settings -> Privacy & Security -> Developer Mode -> Turn ON & reboot.'
Write-Host '  5. Every 7 days: connect USB and reinstall the same .ipa in iloader (all data preserved).'

if ($LaunchAfterInstall -and (Test-Path $iloaderExePath)) {
    Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$iloaderExePath`""
}
