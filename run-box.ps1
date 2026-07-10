param(
  [switch]$Reset,
  [switch]$Provision,
  [switch]$Build,
  [int]$WaitMinutes = 0
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot

function Get-UserWslDistro {
  $distros = wsl -l -q 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ }
  $preferred = @('Ubuntu', 'Ubuntu-24.04', 'Ubuntu-22.04', 'Debian')

  foreach ($name in $preferred) {
    $match = $distros | Where-Object { $_ -eq $name -or $_.StartsWith($name) } | Select-Object -First 1
    if ($match) { return $match }
  }

  return ($distros | Where-Object { $_ -notin @('docker-desktop', 'docker-desktop-data') } | Select-Object -First 1)
}

$Distro = Get-UserWslDistro
if (-not $Distro) {
  throw 'No user WSL distro found. Install Ubuntu: wsl --install -d Ubuntu'
}

$WslRepo = (wsl -d $Distro wslpath -a $RepoRoot).Trim()

$argsList = @()
if ($Reset) { $argsList += '--reset' }
if ($Build) {
  $argsList += '--build'
} elseif ($Provision) {
  $argsList += '--provision'
}
if ($WaitMinutes -gt 0) {
  $argsList += '--wait-minutes'
  $argsList += "$WaitMinutes"
}

$argString = ($argsList -join ' ')

Write-Host "=== macOS build box (WSL) ==="
Write-Host "Distro: $Distro"
Write-Host "Repo:   $WslRepo"

wsl -d $Distro -e bash -lc "cd '$WslRepo' && chmod +x scripts/*.sh scripts/guest/*.sh && bash ./scripts/run-box.sh $argString"
