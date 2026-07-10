param(
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$Args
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
$argString = ($Args -join ' ')

wsl -d $Distro -e bash -lc "cd '$WslRepo' && chmod +x bin/ipabox scripts/*.sh scripts/guest/*.sh && ./bin/ipabox $argString"
