Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-UserWslDistro {
  $distros = wsl -l -q 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ }
  $preferred = @('Ubuntu', 'Ubuntu-24.04', 'Ubuntu-22.04', 'Debian')

  foreach ($name in $preferred) {
    $match = $distros | Where-Object { $_ -eq $name -or $_.StartsWith($name) } | Select-Object -First 1
    if ($match) { return $match }
  }

  $fallback = $distros | Where-Object {
    $_ -notin @('docker-desktop', 'docker-desktop-data')
  } | Select-Object -First 1

  if (-not $fallback) {
    throw @'
No user WSL distro found (only docker-desktop is installed).

Install Ubuntu from PowerShell:
  wsl --install -d Ubuntu

Then reopen Ubuntu and run:
  cd /mnt/c/dev/local-build-box
  bash ./scripts/setup-host.sh
'@
  }

  return $fallback
}

$RepoRoot = Split-Path -Parent $PSScriptRoot
$Distro = Get-UserWslDistro
$WslRepo = (wsl -d $Distro wslpath -a $RepoRoot).Trim()

Write-Host "Using WSL distro: $Distro"
Write-Host "Repo path: $WslRepo"
Write-Host ""
Write-Host "Run setup with:"
Write-Host "  wsl -d $Distro"
Write-Host "  cd $WslRepo"
Write-Host "  bash ./scripts/setup-host.sh"
Write-Host ""

wsl -d $Distro
