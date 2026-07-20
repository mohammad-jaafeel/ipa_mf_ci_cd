# Local Build Box — Cursor / agent integration

Local unsigned builds for **iOS** (macOS VM) and **Android** (WSL, no VM). Run from **Ubuntu WSL**, not `docker-desktop`.

**Status:** iOS pipeline verified Jul 2026 — Expo SDK 54 → `artifacts/ios/{slug}-unsigned-latest.ipa`. Android: `ipabox build android` → `artifacts/android/{slug}-release-latest.apk`. Incremental **build cache** (npm / native dirs / derived data).

**Repo:** `local-build-box` (`c:\dev\local-build-box`). **CLI:** `ipabox`.

## Quick commands

```bash
cd /mnt/c/dev/local-build-box
./bin/ipabox doctor
./bin/ipabox box start
./bin/ipabox box status --json
./bin/ipabox box wait
./bin/ipabox provision              # iOS guest toolchain
./bin/ipabox build ios --json
./bin/ipabox run

# Android (no VM)
./bin/ipabox provision android
./bin/ipabox build android --json
```

Windows: `.\ipabox.ps1 <command>`

## JSON for automation

Use `--json` on status/build for machine-readable output:

```bash
./bin/ipabox box status --json
./bin/ipabox build ios --json
./bin/ipabox build android --json
./bin/ipabox doctor --json
```

### `box status --json` fields

- `container` — `running` | `exited` | `missing`
- `ssh_ready` — guest macOS SSH usable
- `toolchain_ready` — Xcode/Node provisioned on guest
- `kvm` — hardware acceleration available
- `disk.bytes` — VM image size (should grow to GB during install)

### `doctor --json` Android fields

- `android.java` — JDK available
- `android.sdk` — `ANDROID_HOME/platform-tools` present
- `android.toolchain_ready` — `~/.ipabox-android-ready` marker

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | Unknown command / usage |
| 2 | Preflight failed (doctor, missing XCODE_XIP_PATH) |
| 3 | VM or SSH not ready (iOS) |
| 4 | Build failed |

## Agent workflow

### iOS

1. `ipabox doctor --json` — verify Docker + deps
2. `ipabox box start` — ensure VM running
3. `ipabox box wait` — block until SSH (long on first boot without KVM)
4. `ipabox provision` — once; requires `XCODE_XIP_PATH` in `.env`
5. `ipabox build ios --json` — sync app source, build unsigned IPA
6. On failure: `ipabox box diagnose` and `ipabox box logs`

Full unattended iOS pipeline: `ipabox run --json` (fails fast if `XCODE_XIP_PATH` unset).

Bare `ipabox build` is an alias for `ipabox build ios`.

### Android

1. `ipabox doctor --json` — check `android.*` fields
2. `ipabox provision android` — once (JDK 17 + Android SDK; ~2–4 GB)
3. `ipabox build android --json` — **no VM needed**
4. Install: `adb install artifacts/android/{slug}-release-latest.apk`

## Config

Repo `.env` (see `.env.example`):

- `APP_SOURCE_PATH` — WSL path to Expo app (`GROOVY_SOURCE_PATH` still accepted)
- `APP_WORKSPACE_PATH` — sync destination (default `workspace/app`)
- `APP_SLUG` — artifact / scheme prefix (default `groove`)
- `IOS_SCHEME` / `IOS_WORKSPACE` / `IOS_APP_NAME` — optional; default from `APP_SLUG`
- `ANDROID_HOME` — Android SDK root (default `~/.local/share/android-sdk`)
- `ANDROID_BUILD_ROOT` — Linux-native compile tree (default `~/.cache/local-build-box/builds/${APP_SLUG}`)
- `XCODE_XIP_PATH` — Xcode `.xip` for guest provisioning
- `OSX_STORAGE_PATH` — Linux-native VM disk directory
- `DOCKER_OSX_CONTAINER` — legacy installs may use `docker-osx-groove`
- `OSX_SSH_WAIT_MINUTES` — default 1440 (24h)

## Notes

- First macOS boot without KVM can take many hours.
- VM disk must grow under `OSX_STORAGE_PATH/mac_hdd_ng.img`.
- VNC optional: `localhost:5999` (free viewer: [TigerVNC](https://github.com/TigerVNC/tigervnc/releases))
- Artifacts: `artifacts/ios/` and `artifacts/android/`
- **Roadmap:** [`docs/DEV-AGENT-HANDOFF.md`](docs/DEV-AGENT-HANDOFF.md)
