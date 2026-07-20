# Local Build Box

**Local build box for iOS, Android, macOS, and Windows** — unsigned iteration on Windows 11 before cloud or store pipelines.

Build an **unsigned** `.ipa` for your **Expo** app using WSL2, Docker, and a virtualized macOS guest — no Mac hardware or paid Apple Developer account required. Re-sign and sideload with tools like Sideloadly.

> **Verified (Jul 2026):** First successful **Groove** unsigned IPA on this stack — Windows 11 + WSL2 Ubuntu + `sickcodes/docker-osx` (Sonoma) + **Xcode 16.4** + iOS **18.5** platform. Repeat builds: `./bin/ipabox box start && ./bin/ipabox box wait && ./bin/ipabox build`.

> **CLI:** `ipabox` (short command). **Repo:** `local-build-box`. Upgrading from `ipa_mf_ci_cd`? Keep your existing `OSX_STORAGE_PATH` and `DOCKER_OSX_CONTAINER` in `.env` — auto-detection also works.

## Architecture

```text
Windows 11
  └── WSL2 (Ubuntu) — ext4 on your Windows SSD (ext4.vhdx)
        ├── Docker (sickcodes/docker-osx / QEMU + KVM)
        │     └── macOS Sonoma guest (SSH + VNC)
        │           └── xcodebuild + expo prebuild
        ├── VM disk: ~/.local/share/local-build-box/vm-storage/mac_hdd_ng.img
        ├── sync from your Expo project (APP_SOURCE_PATH)
        └── artifacts/ios/*-unsigned-*.ipa
            artifacts/android/*-release-*.apk
```

Android builds run **on WSL** (JDK + Android SDK) — no macOS VM.

## Prerequisites

| Requirement | Notes |
|-------------|-------|
| Windows 11 + **Ubuntu WSL2** | Not the `docker-desktop` distro |
| Docker Desktop | WSL integration enabled for Ubuntu |
| Expo app | With iOS target (prebuild / native modules) |
| Disk space | ~80 GB+ for VM disk, Xcode, iOS platform downloads |
| RAM | 16 GB host recommended; guest uses `OSX_RAM=4` by default |
| Apple ID (free) | Download Xcode `.xip` from [developer.apple.com/download](https://developer.apple.com/download/all/) |
| TigerVNC Viewer | [Windows download](https://github.com/TigerVNC/tigervnc/releases) for VNC setup |

### Critical: Xcode version vs macOS in the VM

The VM runs **macOS Sonoma (14)**. You must use **Xcode 16.x** (e.g. 16.4).

| Xcode | Works in this VM? |
|-------|-------------------|
| **Xcode 16.1–16.4** | Yes — use this |
| **Xcode 26.x** | No — requires macOS 26; GUI shows “can't use this version with this version of macOS” |

Expo SDK 54 needs Xcode **16.1+** minimum. Xcode 16.4 on Sonoma is the right choice.

---

## Phases at a glance

| Phase | One-time? | Command / action |
|-------|-----------|------------------|
| Host setup (Docker, KVM, WSL) | Once | `setup-host.sh`, `.wslconfig` |
| macOS install via VNC | Once | `./bin/ipabox box install` |
| SSH + passwordless sudo | Once | Remote Login + sudoers (below) |
| Xcode + toolchain | Once | `./bin/ipabox provision` |
| iOS platform download | Once | `xcodebuild -downloadPlatform` or Xcode GUI |
| **Build IPA** | Every release | `./bin/ipabox build` |

After a **PC reboot**, start the VM before building:

```bash
./bin/ipabox box start
./bin/ipabox box wait
./bin/ipabox build
```

---

## Quick start

```bash
cd /mnt/c/dev/local-build-box

./bin/ipabox doctor
./bin/ipabox box start
# → one-time macOS install via VNC (see below)
./bin/ipabox box wait
./bin/ipabox provision      # needs XCODE_XIP_PATH in .env
# → one-time iOS platform install (see below)
./bin/ipabox build --json
```

**Windows PowerShell:** `.\ipabox.ps1 <command>` (same commands).

**Full pipeline** (after everything is set up): `./bin/ipabox run`

**Cursor/agents:** [`AGENTS.md`](AGENTS.md) — `--json` output and exit codes.

> Command is **`ipabox`**, not `ipa`. Always: `./bin/ipabox box start`

---

## One-time setup

### 1. Windows: Docker + WSL

**PowerShell (Administrator):**

```powershell
cd c:\dev\local-build-box
.\scripts\install-docker.ps1
```

Docker Desktop → **Use WSL 2 based engine** → enable **Ubuntu** under WSL Integration.

Optional `%USERPROFILE%\.wslconfig`:

```ini
[wsl2]
nestedVirtualization=true
memory=12GB
processors=6
```

Then: `wsl --shutdown` and reopen Ubuntu.

### 2. WSL: Ubuntu + host tools

```powershell
wsl -d Ubuntu
```

```bash
cd /mnt/c/dev/local-build-box
bash ./scripts/setup-host.sh
```

Adds you to the **`kvm`** group. Then:

```powershell
wsl --shutdown
```

Reopen Ubuntu and verify:

```bash
groups                    # must include kvm
./bin/ipabox doctor
```

> Use `bash` or `./bin/ipabox`, never `sh` (CRLF / `pipefail` issues on Windows-edited files).

Optional:

```bash
echo 'export PATH="/mnt/c/dev/local-build-box/bin:$PATH"' >> ~/.bashrc
```

### 3. Configure `.env`

Copy `.env.example` → `.env`.

| Variable | Example | Purpose |
|----------|---------|---------|
| `APP_SOURCE_PATH` | `/mnt/c/dev/my-app` | WSL path to your Expo repo |
| `APP_WORKSPACE_PATH` | `workspace/app` | Sync destination in this repo |
| `APP_SLUG` | `my-app` | Artifact prefix + default iOS scheme |
| `IOS_SCHEME` / `IOS_WORKSPACE` / `IOS_APP_NAME` | (defaults from slug) | Xcode targets |
| `ANDROID_HOME` | `~/.local/share/android-sdk` | Android SDK root (WSL) |
| `GUEST_BUILD_ROOT` | `/Users/mohammadjaafeel/builds/my-app` | Build dir on Mac (**Mac username**) |
| `OSX_SSH_USER` | `mohammadjaafeel` | **Mac** account (from `whoami` in VNC Terminal) |
| `OSX_SSH_PASS` | `your-mac-password` | Mac login password |
| `OSX_STORAGE_PATH` | `/home/you/.local/share/.../vm-storage` | VM disk — **Linux path**, not `/mnt/c` |
| `OSX_RAM` | `4` | Guest RAM (GB) |
| `XCODE_XIP_PATH` | `/mnt/c/Users/you/Downloads/Xcode_16.4.xip` | **Xcode 16.x** for Sonoma |

Deprecated: `GROOVY_SOURCE_PATH` / `GROOVY_WORKSPACE_PATH` still work as aliases for `APP_*`.

**Username cheat sheet:**

| Where | Example | Used for |
|-------|---------|----------|
| Windows login | `jman` | `C:\Users\jman\...` |
| WSL Ubuntu | `jman` | `/home/jman/...` |
| Mac VM | `mohammadjaafeel` | SSH, `GUEST_BUILD_ROOT`, `/Users/...` |

The computer name (“Mohammad's iMac Pro”) is **not** your SSH username. On the Mac: Terminal → `whoami`.

> **Other Expo apps:** set `APP_SOURCE_PATH`, `APP_SLUG`, and optionally `IOS_SCHEME` / `IOS_WORKSPACE` / `IOS_APP_NAME` in `.env`. The iOS recipe is parameterized (`recipes/expo/ios.sh`).

---

## One-time: macOS install (VNC)

`ipabox` starts the installer; you finish setup in VNC. Disk stays ~196 KB until macOS is installed.

```bash
./bin/ipabox box start
./bin/ipabox box status --json
```

Wait 1–2 minutes, then connect VNC.

### VNC connection

| Setting | Value |
|---------|-------|
| Host | `127.0.0.1` |
| Port | **`5999`** only (not 5900) |
| Password | none |

**Windows:** install [TigerVNC Viewer](https://github.com/TigerVNC/tigervnc/releases) → connect to `127.0.0.1:5999`.

**WSL:** `sudo apt install -y tigervnc-viewer` then `vncviewer -SecurityTypes None 127.0.0.1:5999`.

`vncviewer` from PowerShell does not work unless installed on Windows — use TigerVNC app.

Print steps: `./bin/ipabox box install`

### Disk Utility — erase only the large disk

| Disk | Size | Action |
|------|------|--------|
| **QEMU HARDDISK (`disk0`)** | **~275 GB**, Uninitialized | **Erase** → APFS, GUID, “Macintosh HD” |
| `disk2` | ~400 MB | OpenCore/EFI — do not touch |
| `disk1s1` | ~3 GB | Recovery installer — do not touch |

Then: Reinstall macOS → complete setup → **System Settings → Sharing → Remote Login** ON (allow your user).

### Wait for SSH

```bash
./bin/ipabox box wait
```

Disk should grow to many GB: `ls -lh ~/.local/share/local-build-box/vm-storage/mac_hdd_ng.img`

---

## One-time: passwordless sudo (for provision)

Homebrew and Xcode install need `sudo` over SSH. On the Mac (**VNC → Terminal**):

```bash
sudo sh -c 'echo "YOUR_MAC_USERNAME ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/ipabox && chmod 440 /etc/sudoers.d/ipabox'
```

Replace `YOUR_MAC_USERNAME` with `whoami` output. Verify:

```bash
sudo -n true && echo "sudo OK"
```

---

## One-time: Xcode + toolchain (`provision`)

1. Download **Xcode 16.4** (or 16.2+) `.xip` on Windows.
2. Set in `.env`:

```bash
XCODE_XIP_PATH=/mnt/c/Users/you/Downloads/Xcode_16.4.xip
```

3. Run (1–3+ hours first time):

```bash
./bin/ipabox provision
```

This copies the `.xip` to the Mac, expands it, installs Homebrew/Node/CocoaPods, and configures Xcode.

### After provision: ensure Xcode.app is active

If `xcode-select` points at Command Line Tools only:

```bash
# On Mac (VNC → Terminal)
sudo mv ~/Downloads/Xcode.app /Applications/Xcode.app   # if not already there
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
xcodebuild -version    # should show Xcode 16.x
```

---

## One-time: iOS platform (required for `xcodebuild`)

SDK headers alone are not enough. You need the **iOS platform component** (~9 GB).

### Option A — command line (SSH or VNC Terminal)

**Xcode 16.x** (no `-architectureVariant`):

```bash
xcodebuild -downloadPlatform iOS -buildVersion 18.5
```

Use the version matching your SDK (`xcodebuild -showsdks | grep iphoneos`). Takes 30–60+ minutes.

For long downloads over SSH, use `nohup` so a disconnect does not kill it:

```bash
nohup xcodebuild -downloadPlatform iOS -buildVersion 18.5 > ~/ios-platform-download.log 2>&1 &
tail -f ~/ios-platform-download.log
```

### Option B — Xcode GUI (VNC)

1. Open **Xcode.app** (16.4 works on Sonoma)
2. **Xcode → Settings → Platforms** (or Components)
3. Install **iOS 18.5** (or matching SDK)

### Verify

```bash
cd ~/builds/groove   # or your GUEST_BUILD_ROOT
xcodebuild -workspace ios/groove.xcworkspace -scheme groove -showdestinations
```

Must **not** show `iOS X.X is not installed`.

---

## Build an IPA (repeatable)

```bash
cd /mnt/c/dev/local-build-box
./bin/ipabox box start    # if VM was stopped
./bin/ipabox box wait     # if SSH not up yet
./bin/ipabox build ios --json
```

Or: `.\ipabox.ps1 build` (defaults to iOS)

### What the build does

1. Sync Expo project → `workspace/` (excludes `node_modules`, `ios/`, `android/`, `build/`, `.git/`, etc.)
2. Rsync to Mac guest **without wiping** cached dirs on the VM
3. `npm ci` → tests → `expo prebuild` → `pod install` — **skipped when fingerprints match** (see below)
4. Install iOS platform components if missing (`fix-xcode-components.sh`)
5. Unsigned `xcodebuild` → package IPA (incremental derived data in `build/`)
6. Copy to `artifacts/ios/{slug}-<git-hash7>-<timestamp>.ipa`
7. Refresh `{slug}-unsigned-latest.ipa` (hard link or copy — **not** a symlink)
8. Prune older builds per `ARTIFACTS_KEEP` (default 5)

First full compile can take **30–60+ minutes**. **Cached rebuilds** (JS-only changes) are often **5–15 minutes**.

### Build cache (default on)

Guest cache lives at `~/builds/{slug}/` on the macOS VM:

| Layer | Cached when | Invalidated when |
|-------|-------------|------------------|
| `node_modules/` | `package-lock.json` unchanged | lockfile changes, `BUILD_CACHE=0`, `--clean` |
| `ios/` | `app.json` + lockfile + native module config unchanged | Expo config / native deps change, `--clean` |
| `build/` (Xcode derived data) | always kept between builds | `--clean` only |

Fingerprints stored in `.ipabox-cache/` on the guest.

```bash
./bin/ipabox build ios              # incremental (default)
./bin/ipabox build ios --clean      # wipe node_modules, ios/, build/, cache — full rebuild
```

Set `BUILD_CACHE=0` in `.env` to disable caching without wiping the guest tree.

### Expo git warning (harmless)

You may see `No git repo found` during prebuild — sync excludes `.git` on purpose. The build continues; the guest script creates an ephemeral git snapshot to silence this.

---

## Build an Android APK (WSL, no VM)

```bash
./bin/ipabox doctor --json
./bin/ipabox provision android      # once — JDK 17 + Android SDK (~2–4 GB)
./bin/ipabox build android --json
adb install artifacts/android/groove-release-latest.apk
```

No macOS VM is required. Builds run on a **Linux-native** path (`~/.cache/local-build-box/builds/${APP_SLUG}`) to avoid `/mnt/c` filesystem issues, then the APK is copied to `artifacts/android/`.

Enable USB debugging on the phone (or use an emulator) for `adb install`.

### What the Android build does

1. Sync Expo project → workspace (excludes `android/`, `node_modules`, etc.)
2. `npm ci` → tests → `expo prebuild --platform android`
3. `./gradlew assembleRelease` → APK
4. Publish under `artifacts/android/{slug}-release-latest.apk`

---

## Where files live

| What | Location |
|------|----------|
| VM disk | `~/.local/share/local-build-box/vm-storage/mac_hdd_ng.img` (WSL ext4) |
| Windows path to VM disk | `\\wsl.localhost\Ubuntu\home\<you>\.local\share\local-build-box\vm-storage\` |
| App source | `APP_SOURCE_PATH` (synced each build) |
| IPA output | `artifacts/ios/{slug}-<hash7>-<YYYYMMDD-HHMMSS>.ipa` |
| IPA latest | `artifacts/ios/{slug}-unsigned-latest.ipa` |
| IPA manifest | `artifacts/ios/{slug}-unsigned-latest.json` |
| APK output | `artifacts/android/{slug}-<hash7>-<YYYYMMDD-HHMMSS>.apk` |
| APK latest | `artifacts/android/{slug}-release-latest.apk` |
| Retention | `ARTIFACTS_KEEP` in `.env` (default **5** per platform) |

### Why did `-latest` show 0 KB in Explorer?

Older builds used a **symlink** (`ln -s`). Windows Explorer on `/mnt/c/` reports WSL symlinks as **0 bytes** even though the real IPA is ~270 MB. Current builds use a **hard link** (or a full copy if hard links fail), so `-latest` shows the correct size. If you still see 0 KB, delete the `-latest` file and rebuild, or sideload the timestamped artifact from the build summary / manifest.

Keep `OSX_STORAGE_PATH` on the **Linux filesystem** (`/home/...`), not `/mnt/c/`, for QEMU stability.

---

## `ipabox` command reference

| Command | Description |
|---------|-------------|
| `ipabox doctor` | Docker, KVM, deps, Android SDK, disk space |
| `ipabox box start` | Start macOS VM |
| `ipabox box stop` | Stop VM |
| `ipabox box status [--json]` | Container, SSH, disk, toolchain |
| `ipabox box wait [--minutes N]` | Wait for SSH |
| `ipabox box reset` | Wipe VM disk |
| `ipabox box install` | VNC macOS install steps |
| `ipabox box logs [-f]` | Container logs |
| `ipabox box diagnose` | Full diagnostics |
| `ipabox provision [ios\|android]` | iOS: Xcode on guest; android: JDK + SDK on WSL |
| `ipabox build [ios\|android] [--clean]` | Unsigned IPA or release APK |
| `ipabox run` | start → wait → provision → build ios |

---

## Troubleshooting

### Host / WSL / Docker

| Symptom | Fix |
|---------|-----|
| `docker-desktop:` prompt | `wsl -d Ubuntu` — wrong distro |
| `WARN: /dev/kvm not available` | `sudo usermod -aG kvm $USER` → `wsl --shutdown` |
| `illegal option -o pipefail` | Use `bash` or `./bin/ipabox`, not `sh` |
| `error: VM not running` | `./bin/ipabox box start` then `box wait` |
| `command not found: ipabox` | Use `./bin/ipabox`, not `ipa` |
| Disk stuck at **196 KB** | macOS not installed — complete VNC install |
| High `restart_count` | `OSX_RAM=4`, Linux `OSX_STORAGE_PATH`, `./bin/ipabox box reset` |

### VNC

| Symptom | Fix |
|---------|-----|
| `vncviewer` not found in PowerShell | Install TigerVNC **on Windows**, connect to `127.0.0.1:5999` |
| VNC auth failed | Port **5999**, no password |
| Connection drops | Wait 2 min after `box start`; retry |

### SSH / Mac guest

| Symptom | Fix |
|---------|-----|
| SSH timeout | Enable **Remote Login**; check `OSX_SSH_USER` / `OSX_SSH_PASS` (Mac credentials) |
| `Need sudo access` during provision | Run passwordless sudo step (above) |
| `xcode-select` → CommandLineTools | `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` |
| Xcode.app in `~/Downloads` only | `sudo mv ~/Downloads/Xcode.app /Applications/` |

### Xcode / build

| Symptom | Fix |
|---------|-----|
| “Can't use Xcode 26 with this macOS” | Use **Xcode 16.4** `.xip`, not 26.x |
| `iOS X.X is not installed` | `xcodebuild -downloadPlatform iOS -buildVersion X.X` or Xcode → Platforms |
| `invalid option -architectureVariant` | Xcode 16.x — omit that flag |
| CocoaPods UTF-8 error | Fixed in build script (`LANG=en_US.UTF-8`) |
| CocoaPods gem / Ruby error | Uses Homebrew CocoaPods (not system Ruby gem) |
| `CoreSimulator` / plug-in failed | System packages install via `fix-xcode-components.sh` |
| `Xcode not found` on build | Run `./bin/ipabox provision`; check `xcode-select -p` |
| `Toolchain already provisioned` but Xcode missing | Re-run `provision` (detects missing `xcodebuild`) |

### Paste logs into Cursor

```bash
./bin/ipabox box status --json
./bin/ipabox box logs
```

See also [`AGENTS.md`](AGENTS.md).

---

## Legal

Running macOS on non-Apple hardware violates Apple's EULA. For **private local development only**.

## Future

- Parametrize guest build script for any Expo app (scheme/workspace from config)
- Signed ad-hoc builds: `config/exportOptions.plist` template
