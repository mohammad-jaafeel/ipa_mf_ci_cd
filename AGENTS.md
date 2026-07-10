# ipabox — Cursor / agent integration

Local headless macOS VM + unsigned Groove IPA builds. Run from **Ubuntu WSL**, not `docker-desktop`.

## Quick commands

```bash
cd /mnt/c/dev/ipa_mf_ci_cd
./bin/ipabox doctor
./bin/ipabox box start
./bin/ipabox box status --json
./bin/ipabox box wait
./bin/ipabox provision
./bin/ipabox build --json
./bin/ipabox run
```

Windows: `.\ipabox.ps1 <command>`

## JSON for automation

Use `--json` on status/build for machine-readable output:

```bash
./bin/ipabox box status --json
./bin/ipabox build --json
./bin/ipabox doctor --json
```

### `box status --json` fields

- `container` — `running` | `exited` | `missing`
- `ssh_ready` — guest macOS SSH usable
- `toolchain_ready` — Xcode/Node provisioned on guest
- `kvm` — hardware acceleration available
- `disk.bytes` — VM image size (should grow to GB during install)

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | Unknown command / usage |
| 2 | Preflight failed (doctor, missing XCODE_XIP_PATH) |
| 3 | VM or SSH not ready |
| 4 | Build failed |

## Agent workflow

1. `ipabox doctor --json` — verify Docker + deps
2. `ipabox box start` — ensure VM running
3. `ipabox box wait` — block until SSH (long on first boot without KVM)
4. `ipabox provision` — once; requires `XCODE_XIP_PATH` in `.env`
5. `ipabox build --json` — sync `../groovy`, build unsigned IPA
6. On failure: `ipabox box diagnose` and `ipabox box logs`

Full unattended pipeline: `ipabox run --json` (fails fast if `XCODE_XIP_PATH` unset).

## Config

Repo `.env` (see `.env.example`):

- `GROOVY_SOURCE_PATH` — WSL path to Expo app
- `XCODE_XIP_PATH` — Xcode `.xip` for guest provisioning
- `OSX_STORAGE_PATH` — Linux-native VM disk directory
- `OSX_SSH_WAIT_MINUTES` — default 1440 (24h)

## Notes

- First macOS boot without KVM can take many hours.
- VM disk must grow under `OSX_STORAGE_PATH/mac_hdd_ng.img`.
- VNC optional: `localhost:5999` (free viewer: [TigerVNC](https://github.com/TigerVNC/tigervnc/releases))
