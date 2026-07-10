#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Install Docker Desktop on Windows 11 and enable WSL2 integration prerequisites.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-Command($Name) {
  return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

Write-Host '=== Docker Desktop installer (Windows 11) ==='

$features = @(
  'VirtualMachinePlatform',
  'Microsoft-Windows-Subsystem-Linux'
)

foreach ($feature in $features) {
  $state = (Get-WindowsOptionalFeature -Online -FeatureName $feature).State
  if ($state -ne 'Enabled') {
    Write-Host "Enabling Windows feature: $feature"
    Enable-WindowsOptionalFeature -Online -FeatureName $feature -NoRestart -All | Out-Null
  }
}

if (-not (Test-Command wsl)) {
  throw 'WSL is not installed. Install a distro first: wsl --install'
}

Write-Host 'WSL status:'
wsl --status
wsl -l -v

if (-not (Test-Command winget)) {
  throw 'winget is required to install Docker Desktop.'
}

$dockerDesktop = Get-Command 'Docker Desktop.exe' -ErrorAction SilentlyContinue
if (-not $dockerDesktop) {
  Write-Host 'Installing Docker Desktop via winget (this can take several minutes)...'
  winget install -e --id Docker.DockerDesktop --accept-package-agreements --accept-source-agreements
} else {
  Write-Host 'Docker Desktop already installed.'
}

Write-Host ''
Write-Host 'Manual steps after install:'
Write-Host '  1. Launch Docker Desktop and finish first-run setup.'
Write-Host '  2. Settings -> General -> Use the WSL 2 based engine (enabled).'
Write-Host '  3. Settings -> Resources -> WSL Integration -> enable your distro.'
Write-Host '  4. Reboot if Windows asked for a restart.'
Write-Host '  5. In WSL: cd to this repo and run ./scripts/setup-host.sh'
Write-Host ''
Write-Host 'Optional (faster macOS VM): enable nested virtualization in .wslconfig:'
Write-Host @'
  Create C:\Users\<you>\.wslconfig:
    [wsl2]
    nestedVirtualization=true
    memory=12GB
    processors=6
  Then: wsl --shutdown
'@
