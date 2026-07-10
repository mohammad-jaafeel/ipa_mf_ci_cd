# Local Headless iOS Build (Mac-Free)

Build an **unsigned** `.ipa` for your **Expo** app on Windows 11 using WSL2, Docker, and a virtualized macOS guest — no Mac hardware or paid Apple Developer account required for unsigned builds. Re-sign and sideload with tools like Sideloadly.

## Architecture

```text
Windows 11
  └── WSL2 (Ubuntu) — Linux filesystem on your Windows SSD (ext4.vhdx)
        ├── Docker (sickcodes/docker-osx / QEMU + KVM)
        │     └── macOS guest (SSH + VNC)
        │           └── xcodebuild + expo prebuild
        ├── VM disk: ~/.local/share/ipa_mf_ci_cd/vm-storage/mac_hdd_ng.img
        ├── sync from your Expo project (GROOVY_SOURCE_PATH)
        └── artifacts/*-unsigned-*.ipa
```

## Prerequisites

- Windows 11 with **Ubuntu WSL2** (not `docker-desktop` distro)
- Docker Desktop with WSL integration enabled for Ubuntu
- An **Expo** project with an iOS target (prebuild / native modules)
- ~80 GB free space for VM disk + Xcode (grows during macOS install)
- 16 GB RAM recommended (`OSX_RAM=4` for the guest by default)
- Free Apple ID to download Xcode `.xip` (no paid developer account for unsigned builds)
- **TigerVNC Viewer** (free) for one-time macOS install: [GitHub releases](https://github.com/TigerVNC/tigervnc/releases)

## Quick start (`ipabox` CLI)

```bash
cd /mnt/c/dev/ipa_mf_ci_cd

./bin/ipabox doctor          # check Docker, KVM, deps
./bin/ipabox box start       # start macOS VM
# → complete one-time macOS install via VNC (see below)
./bin/ipabox box wait        # wait for SSH
./bin/ipabox provision       # install Xcode (needs XCODE_XIP_PATH in .env)
./bin/ipabox build --json    # build unsigned IPA
```

From Windows PowerShell: `.\ipabox.ps1 doctor`, `.\ipabox.ps1 box start`, etc.

Full unattended pipeline (after macOS + Xcode are set up): `./bin/ipabox run`

Cursor/agents: see [`AGENTS.md`](AGENTS.md) for `--json` output and exit codes.

---

## One-time setup

### 1. Windows: Docker + WSL

**PowerShell (Administrator):**

```powershell
cd c:\dev\ipa_mf_ci_cd
.\scripts\install-docker.ps1
```

Docker Desktop:

1. Finish first-run setup
2. **Settings → General → Use the WSL 2 based engine**
3. **Settings → Resources → WSL Integration → enable Ubuntu**

Optional — `%USERPROFILE%\.wslconfig`:

```ini
[wsl2]
nestedVirtualization=true
memory=12GB
processors=6
```

Then: `wsl --shutdown` and reopen Ubuntu.

### 2. WSL: Ubuntu + host dependencies

**Do not use the `docker-desktop:` WSL distro.** Open Ubuntu:

```powershell
wsl -d Ubuntu
```

```bash
cd /mnt/c/dev/ipa_mf_ci_cd
bash ./scripts/setup-host.sh
```

This installs `rsync`, `sshpass`, etc., creates `.env`, and adds your user to the **`kvm`** group.

**After setup-host adds you to `kvm`:**

```powershell
wsl --shutdown
```

Reopen Ubuntu, then verify:

```bash
groups                    # must include kvm
./bin/ipabox doctor       # should show KVM available
```

> Always use `bash ./scripts/...` or `./bin/ipabox`, never `sh`.

Optional PATH:

```bash
echo 'export PATH="/mnt/c/dev/ipa_mf_ci_cd/bin:$PATH"' >> ~/.bashrc
```

### 3. Configure `.env` for your app

Copy `.env.example` → `.env` and point it at **your Expo project**:

| Variable | Example | Purpose |
|----------|---------|---------|
| `GROOVY_SOURCE_PATH` | `/mnt/c/dev/my-app` | WSL path to your Expo app repo |
| `GROOVY_WORKSPACE_PATH` | `workspace/my-app` | Local sync destination inside this repo |
| `GUEST_BUILD_ROOT` | `/Users/user/builds/my-app` | Build directory on the macOS guest |
| `OSX_STORAGE_PATH` | `~/.../vm-storage` | VM disk directory (**Linux path**, not `/mnt/c`) |
| `OSX_RAM` | `4` | Guest RAM (GB) |
| `OSX_CORES` | `2` | Guest CPU cores |
| `OSX_SSH_WAIT_MINUTES` | `1440` | SSH wait timeout (24h) |
| `XCODE_XIP_PATH` | _(empty)_ | Path to downloaded Xcode `.xip` |

The default `.env.example` values target a sibling repo at `/mnt/c/dev/groovy` as a reference setup. Change them to match your project layout.

> **Note:** The guest build script (`scripts/guest/build-groove.sh`) is still Groove-specific (scheme name, workspace path). For another app, copy and adapt that script or adjust `build-ios-local.sh` to invoke your own guest build script. Full parametrization is planned; for now, configure paths in `.env` and tailor the guest build step.

---

## One-time macOS install (VNC) — required

`ipabox` boots the installer but **cannot** complete macOS setup for you. The VM disk stays ~196 KB until you install macOS manually.

### Start the VM

```bash
./bin/ipabox box start
./bin/ipabox box status --json   # qemu_running: true, restart_count stable
```

Wait **1–2 minutes** after start before connecting VNC.

### Connect VNC (free)

**Port `5999` only** — do not use 5900 (QEMU uses it internally).

**WSL:**

```bash
sudo apt install -y tigervnc-viewer
vncviewer -SecurityTypes None 127.0.0.1:5999
```

**Windows:** TigerVNC Viewer → `127.0.0.1:5999` — no password.

If connection drops: wait 30s and retry (QEMU may still be booting).

Print full steps anytime: `./bin/ipabox box install`

### Disk Utility — which disk to erase

In Disk Utility you will see **three** items. **Only erase the large one:**

| Disk | Size | What it is | Action |
|------|------|------------|--------|
| **QEMU HARDDISK Media** (`disk0`) | **~275 GB**, Uninitialized | Persistent install target (`mac_hdd_ng.img`) | **Erase this** |
| QEMU HARDDISK Media (`disk2`) | ~400 MB | OpenCore / EFI boot | Do not touch |
| `disk1s1` | ~3 GB, mounted `/` | macOS Recovery installer | Do not touch |

Steps:

1. Select the **~275 GB** uninitialized **QEMU HARDDISK Media**
2. **Erase** → Name: `Macintosh HD` → Format: **APFS** → Scheme: **GUID**
3. Quit Disk Utility → **Reinstall macOS** → select the disk you erased
4. Complete setup (Apple ID optional)
5. Enable **Remote Login**: System Settings → General → Sharing → **Remote Login**

### Wait for SSH

```bash
./bin/ipabox box wait
```

Watch host disk grow (should reach **many GB** during install):

```bash
ls -lh ~/.local/share/ipa_mf_ci_cd/vm-storage/mac_hdd_ng.img
```

---

## Where files live on your PC

| What | Location |
|------|----------|
| VM disk (`mac_hdd_ng.img`) | WSL Linux home: `~/.local/share/ipa_mf_ci_cd/vm-storage/` |
| Windows path | `\\wsl.localhost\Ubuntu\home\<you>\.local\share\ipa_mf_ci_cd\vm-storage\` |
| Physical drive | Inside Ubuntu's **ext4.vhdx** on your **Windows system drive (C:)** by default |
| App source | `GROOVY_SOURCE_PATH` in `.env` (synced each build) |
| Build output | `artifacts/` in this repo |

The **~275 GB** in Disk Utility is the **virtual** size of the QEMU disk, not a separate Windows partition.

To use a different drive later (e.g. NVMe `E:`), you can change `OSX_STORAGE_PATH` in `.env` — NTFS paths (`/mnt/e/...`) are less reliable for QEMU than the default Linux path.

---

## Provision Xcode (one-time)

Download **Xcode .xip** with a free Apple ID: [developer.apple.com/download](https://developer.apple.com/download/all/)

Add to `.env`:

```bash
XCODE_XIP_PATH=/mnt/c/Users/you/Downloads/Xcode_16.2.xip
```

```bash
./bin/ipabox provision
```

---

## Build an IPA

```bash
./bin/ipabox build --json
```

Or from Windows: `.\ipabox.ps1 build`

This will:

1. Sync your Expo project (`GROOVY_SOURCE_PATH`) → `GROOVY_WORKSPACE_PATH` (excludes `node_modules`, `ios/`, etc.)
2. Upload sources to the macOS guest over SSH
3. Run `npm ci`, tests, `expo prebuild`, `pod install`, unsigned `xcodebuild`
4. Copy the IPA to `artifacts/` with a timestamped filename

---

## `ipabox` command reference

| Command | Description |
|---------|-------------|
| `ipabox doctor` | Check Docker, KVM, dependencies, disk space |
| `ipabox box start` | Start macOS VM container |
| `ipabox box stop` | Stop VM |
| `ipabox box status [--json]` | Container, SSH, disk size, CPU |
| `ipabox box wait` | Block until guest SSH is ready |
| `ipabox box reset` | Wipe VM disk and start fresh |
| `ipabox box install` | Print VNC install instructions |
| `ipabox box logs [-f]` | Container logs |
| `ipabox box diagnose` | Full diagnostic dump |
| `ipabox provision` | Install Xcode toolchain on guest |
| `ipabox build [--json]` | Build unsigned IPA from configured app |
| `ipabox run` | Full pipeline: start → wait → provision → build |

---

## Troubleshooting

| Symptom | Action |
|---------|--------|
| `WARN: /dev/kvm not available` but `/dev/kvm` exists | `sudo usermod -aG kvm $USER` then `wsl --shutdown` |
| `docker-desktop:` prompt | Wrong distro — `wsl -d Ubuntu` |
| `illegal option -o pipefail` | Use `bash` or `./bin/ipabox`, not `sh` |
| `OSX_STORAGE_PATH` empty / compose error | Use `./bin/ipabox` or `docker compose --env-file .env ...` |
| Disk stuck at **196 KB** | macOS not installed yet — complete VNC install (Disk Utility → Erase → Reinstall) |
| VNC auth failed | Use port **5999**, no password, `-SecurityTypes None` |
| VNC connection dropped | Wait 2 min after `box start`; retry |
| `Address already in use` on port 5900 | Do not map VNC to 5900 — we use **5999** |
| `gtk initialization failed` | Container exited — ensure `EXTRA=-display none -vnc 0.0.0.0:99` in compose |
| High `restart_count` | `./bin/ipabox box reset` then `box start` |
| ALSA / audio errors in logs | Harmless — ignore for headless builds |
| QEMU CPU ~100% | Normal during install |
| SSH timeout | First boot takes hours; run `./bin/ipabox box wait` |
| `docker not found` | Install Docker Desktop; enable WSL integration for Ubuntu |
| Build fails | `./bin/ipabox box logs` — paste into Cursor; see `AGENTS.md` |

---

## Legal

Running macOS on non-Apple hardware violates Apple's EULA. This setup is for **private local development only**.

## Future: signed ad-hoc builds

`config/exportOptions.plist` is a template if you later add an Apple Developer account. The current pipeline builds unsigned IPAs with signing disabled.
