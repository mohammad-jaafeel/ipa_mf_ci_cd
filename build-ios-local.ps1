Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = $PSScriptRoot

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

Write-Host "=== Local iOS build (WSL orchestration) ==="
Write-Host "WSL distro: $Distro"
Write-Host "Repo (WSL): $WslRepo"

if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) {
  throw 'WSL is not available on this machine.'
}

wsl -d $Distro -e bash -lc "cd '$WslRepo' && chmod +x scripts/*.sh scripts/guest/*.sh && bash ./scripts/build-ios-local.sh"

$Latest = Join-Path $RepoRoot 'artifacts\ios\groove-unsigned-latest.ipa'
$Manifest = Join-Path $RepoRoot 'artifacts\ios\groove-unsigned-latest.json'

if (Test-Path $Latest) {
  $item = Get-Item $Latest
  Write-Host ""
  Write-Host "Latest alias: $Latest ($($item.Length) bytes)"
  if ($item.Length -eq 0) {
    Write-Host "  WARNING: 0 bytes — an old WSL symlink may remain. Use the timestamped IPA under artifacts\ios\ or rebuild."
  } else {
    Write-Host "  (Hard link or copy — not a 0 KB symlink.)"
  }
}

if (Test-Path $Manifest) {
  $meta = Get-Content $Manifest -Raw | ConvertFrom-Json
  $file = if ($meta.ipa_file) { $meta.ipa_file } else { $meta.artifact_file }
  Write-Host "Timestamped IPA: $file (git $($meta.git_short))"
  Write-Host "Retention: $($meta.artifacts_kept) kept (ARTIFACTS_KEEP=$($meta.artifacts_keep))"
}
