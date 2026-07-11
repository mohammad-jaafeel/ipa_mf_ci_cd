# Dev Agent Handoff — Local Build Box (OSS Roadmap)

**Audience:** Cursor / dev agent implementing the next phase  
**Repo:** `local-build-box` (`/mnt/c/dev/local-build-box`)  
**Last updated:** July 2026  
**Status:** iOS pipeline **verified** — first unsigned IPA built on Windows 11 + WSL2 + headless macOS VM

---

## 1. Executive summary

Transform this repo from a **Groove-specific iOS IPA builder** into an **open-source local build box** for indie/side-project developers on Windows:

> **Build and install your app locally on iOS, Android, macOS, and Windows — unsigned, for free iteration — before using official Apple / Google / Microsoft store pipelines.**

### Product boundaries (intentional)

| In scope | Out of scope (v1) |
|----------|-------------------|
| Unsigned local builds | App Store / Play / Microsoft Store submission |
| Sideload / adb install / local run | Code signing, provisioning profiles, notarization |
| Expo-first recipes | Full EAS / Fastlane parity |
| Windows 11 + WSL2 host | Cloud CI product |
| Cursor-friendly `--json` CLI | Paid macOS cloud minutes |

### Why this exists

- GitHub Actions macOS runners cost **10×** Linux minutes.
- Expo EAS Build requires cloud macOS for iOS.
- Corporate CI is often unavailable for personal projects.
- A Windows dev with no Mac hardware still needs iOS iteration — this repo virtualizes macOS locally.

---

## 2. Current state (what works today)

### Verified stack (Jul 2026)

- **Host:** Windows 11, Ubuntu WSL2 (not `docker-desktop` distro)
- **VM:** `sickcodes/docker-osx` (macOS Sonoma), QEMU + KVM
- **Toolchain:** Xcode **16.4** (must be 16.x — **not** 26.x on Sonoma), iOS **18.5** platform
- **App:** Groove (Expo SDK 54) — reference app, should be decoupled
- **Output:** `artifacts/groove-unsigned-latest.ipa`

### Repeat build flow

```bash
cd /mnt/c/dev/local-build-box
./bin/ipabox box start
./bin/ipabox box wait
./bin/ipabox build --json
```

### One-time setup phases

| Phase | Command / action |
|-------|------------------|
| Host (Docker, KVM, deps) | `bash ./scripts/setup-host.sh` |
| macOS install (VNC) | `./bin/ipabox box install` → TigerVNC `127.0.0.1:5999` |
| Xcode + guest toolchain | `./bin/ipabox provision` (needs `XCODE_XIP_PATH`) |
| iOS platform component | `fix-xcode-components.sh` / `xcodebuild -downloadPlatform iOS` |

See `README.md` and `AGENTS.md` for operational detail.

### Architecture today

```text
Windows 11
  └── WSL2 (Ubuntu)
        ├── Docker (sickcodes/docker-osx)
        │     └── macOS Sonoma guest (SSH :50922, VNC :5999)
        │           └── xcodebuild + expo prebuild + CocoaPods
        ├── sync from GROOVY_SOURCE_PATH
        └── artifacts/*.ipa
```

---

## 3. Naming (decided July 2026)

| Item | Name |
|------|------|
| **GitHub repo** | local-build-box |
| **CLI** | ipabox (keep — stable for agents/docs) |
| **Default VM storage** | ~/.local/share/local-build-box/vm-storage |
| **Default container** | docker-osx-local-build-box |

**Migration:** Existing installs keep working via auto-detection of legacy ipa_mf_ci_cd storage path and docker-osx-groove container. Set explicitly in .env if needed.

**Future (optional):** CLI alias uildbox in a later release cycle.

## 4. Target architecture

Do **not** build one monolithic build script. Use three layers:

```text
┌─────────────────────────────────────────────────────────┐
│  CLI (ipabox / buildbox)                                │
│  doctor | box * | provision | build <platform> | run    │
└──────────────────────────┬──────────────────────────────┘
                           │
         ┌─────────────────┼─────────────────┐
         ▼                 ▼                 ▼
┌─────────────┐  ┌─────────────┐  ┌─────────────┐
│  Recipes    │  │  Sync       │  │  Artifacts  │
│  (per stack │  │  app source │  │  per platform│
│   × platform)│  │  to workspace│  │  directory  │
└──────┬──────┘  └─────────────┘  └─────────────┘
       │
       ▼
┌──────────────────────────────────────────────────────────┐
│  Runtimes (where compiles actually happen)               │
│  • WSL Linux     → Android                               │
│  • macOS guest VM → iOS, macOS desktop                   │
│  • Windows host  → Windows desktop (RN Windows, MSBuild) │
└──────────────────────────────────────────────────────────┘
```

### Design rules

1. **Shared:** config, sync, artifact layout, CLI, `--json` output, agent docs.
2. **Per platform:** recipe script + runtime selection.
3. **Per stack:** recipe directory (`recipes/expo/`, `recipes/react-native/`, custom hook).
4. **Apple targets share one VM** — do not run Android inside the macOS guest.
5. **Backward compatible:** deprecated `GROOVY_*` env vars aliased to `APP_*` for one release cycle.

---

## 5. Platform matrix (feasibility)

| Target | Runtime | Toolchain | Output | Feasibility | Notes |
|--------|---------|-----------|--------|-------------|-------|
| **iOS** | macOS VM | Xcode, CocoaPods, Expo prebuild | `.ipa` | **Done** | Core value prop |
| **Android** | WSL (no VM) | JDK 17, Android SDK, Gradle | `.apk` / `.aab` | **High** | Best next milestone |
| **macOS desktop** | macOS VM | Same Xcode as iOS | `.app` | **Medium** | New guest recipe |
| **Windows** | Windows host | VS Build Tools, Windows SDK, MSBuild | `.msix` / loose | **Medium** | Invoke from `ipabox.ps1`, not WSL |
| **Web** | WSL | `expo export` | static | Easy | Optional; not core |

### React Native / Expo platform reality

**Cross-platform = shared source code, not one shared binary.**

| Layer | iOS | Android | Web | macOS | Windows |
|-------|-----|---------|-----|-------|---------|
| RN core | ✓ | ✓ | via RN Web | via RN macOS | via RN Windows |
| Expo (first-class) | ✓ | ✓ | ✓ | Limited | No |

Default OSS recipe: **Expo**. Bare RN and custom hooks later.

---

## 6. Build process primer (code → usable app)

For the implementing agent and future docs — high-level pipeline every platform follows:

```text
1. Source       TS/JS + React (app/, package.json, app.config)
2. Dev loop     Metro bundler → Expo Go or dev build (not production path)
3. Native proj  expo prebuild OR committed ios/ android/ folders
4. Native deps  CocoaPods (iOS/macOS) | Gradle (Android)
5. JS bundle    Metro production bundle embedded in native binary
6. Compile      xcodebuild | gradlew | msbuild  (platform-specific)
7. Package      .ipa | .apk/.aab | .app | .msix
8. Install      sideload / adb / local run  (unsigned — our scope)
9. Store        signing + upload  (explicitly OUT OF SCOPE)
```

### iOS (current ipabox flow)

```text
rsync app → workspace
  → ssh macOS guest
  → npm ci && npm test
  → expo prebuild --platform ios --clean
  → pod install
  → fix-xcode-components.sh (iOS platform SDK)
  → xcodebuild (unsigned)
  → zip Payload → .ipa
  → scp to artifacts/
```

### Android (target flow)

```text
rsync app → workspace
  → on WSL (no VM):
  → npm ci && npm test
  → expo prebuild --platform android --clean
  → cd android && ./gradlew assembleRelease
  → cp APK to artifacts/android/
```

### macOS desktop (target flow)

Same as iOS through prebuild, then:

```text
expo prebuild --platform macos --clean
xcodebuild -destination 'platform=macOS' ...
→ .app in artifacts/macos/
```

---

## 7. Groove decoupling (required for OSS)

### Current Groove coupling

| Location | Groove-specific |
|----------|-----------------|
| `scripts/common.sh` | `GROOVY_*`, `GUEST_BUILD_ROOT=.../groove`, `.groove-toolchain-ready`, `docker-osx-groove` |
| `scripts/sync-groovy.sh` | Name, error messages |
| `scripts/build-ios-local.sh` | Calls sync-groovy, build-groove, groove artifact names |
| `scripts/guest/build-groove.sh` | scheme `groove`, workspace `ios/groove.xcworkspace` |
| `scripts/guest/fix-xcode-components.sh` | Hardcoded groove scheme/workspace |
| `scripts/guest/provision-toolchain.sh` | `~/builds/groove`, `.groove-toolchain-ready` |
| `docker/docker-compose.yml` | `container_name: docker-osx-groove` |
| `.env.example` | Groove paths |
| `config/exportOptions.plist` | `com.groove.app` |
| `.gitignore` | `workspace/groovy/` |
| `bin/ipabox` | Help text, `groove-unsigned-latest.ipa` |
| `AGENTS.md`, `README.md` | Groove references |

### Target env / config

**`.env` (machine-specific):**

```bash
APP_SOURCE_PATH=/mnt/c/dev/my-expo-app
APP_WORKSPACE_PATH=workspace/app
APP_SLUG=my-app

# iOS/macOS (optional — auto-detect from Expo slug later)
IOS_SCHEME=my-app
IOS_WORKSPACE=ios/my-app.xcworkspace
IOS_APP_NAME=my-app

# Android
ANDROID_VARIANT=release
ANDROID_OUTPUT=apk   # apk | aab

GUEST_BUILD_ROOT=/Users/user/builds/${APP_SLUG}
GUEST_TOOLCHAIN_MARKER=/Users/user/.ipabox-toolchain-ready
DOCKER_OSX_CONTAINER=docker-osx-ipabox

# Deprecated aliases (read both, warn once):
# GROOVY_SOURCE_PATH → APP_SOURCE_PATH
# GROOVY_WORKSPACE_PATH → APP_WORKSPACE_PATH
```

**Optional `box.yaml` in project or repo root:**

```yaml
project:
  path: /mnt/c/dev/my-app
  slug: my-app
  stack: expo   # expo | react-native | custom

targets:
  ios:
    scheme: my-app
    workspace: ios/my-app.xcworkspace
  android:
    variant: release
    output: apk
  macos:
    scheme: my-app
  windows:
    configuration: Release
```

### File renames

| Old | New |
|-----|-----|
| `scripts/sync-groovy.sh` | `scripts/sync-app.sh` |
| `scripts/guest/build-groove.sh` | `recipes/expo/ios.sh` (or `scripts/guest/build-expo-ios.sh`) |
| — | `recipes/expo/android.sh` |
| — | `recipes/expo/macos.sh` |
| — | `scripts/host/build-android.sh` (orchestrator on WSL) |

### Artifact layout

```text
artifacts/
  ios/my-app-unsigned-20260711.ipa
  ios/my-app-unsigned-latest.ipa      → symlink
  android/my-app-release-20260711.apk
  macos/my-app-20260711.app
  windows/...
```

### Migration for existing Groove users

In `load_env()`:

```bash
APP_SOURCE_PATH="${APP_SOURCE_PATH:-${GROOVY_SOURCE_PATH:-/mnt/c/dev/groovy}}"
IOS_SCHEME="${IOS_SCHEME:-groove}"
IOS_WORKSPACE="${IOS_WORKSPACE:-ios/groove.xcworkspace}"
IOS_APP_NAME="${IOS_APP_NAME:-groove}"
```

No VM reset required. Guest marker can accept both `.groove-toolchain-ready` and `.ipabox-toolchain-ready` during transition.

---

## 8. Target CLI design

```bash
# Diagnostics
ipabox doctor [--json]
ipabox box start | stop | wait | status | reset | install | logs | diagnose

# Provision (per runtime)
ipabox provision              # macOS guest: Xcode, CocoaPods, Node
ipabox provision android      # WSL: JDK 17, Android SDK
ipabox provision windows      # Windows: VS Build Tools (PowerShell)

# Build (per platform)
ipabox build ios [--json]
ipabox build android [--json]
ipabox build macos [--json]
ipabox build windows [--json]
ipabox build all              # android always; ios/macos if VM up; windows on Windows host

# Stack / recipe override
ipabox build ios --stack expo
ipabox build ios --recipe ./my-team/ios.sh

# Full pipeline (iOS path, existing)
ipabox run [--json]
```

### JSON build result (target)

```json
{
  "ok": true,
  "platform": "android",
  "artifact_path": "artifacts/android/my-app-release-20260711.apk",
  "message": "build complete"
}
```

### Exit codes (keep existing)

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | Unknown command |
| 2 | Preflight failed |
| 3 | VM / SSH not ready |
| 4 | Build failed |

---

## 9. Implementation milestones

### M1 — Foundation + de-Groove (1–2 days) **PRIORITY**

- [ ] Rename env vars; alias deprecated `GROOVY_*`
- [ ] `sync-app.sh` with generic messages
- [ ] Extract `recipes/expo/ios.sh` from `build-groove.sh`; parameterize scheme/workspace/app name
- [ ] Update `fix-xcode-components.sh` to use env vars
- [ ] Artifact dirs: `artifacts/ios/` + generic naming
- [ ] `docker-osx-ipabox` container name (or env-driven)
- [ ] `.ipabox-toolchain-ready` marker
- [ ] Fix `exportOptions.plist` → `com.example.app` placeholders
- [ ] Update README, AGENTS.md (generic example app)
- [ ] Add `LICENSE` (MIT recommended)
- [ ] **Verify:** Groove still builds via deprecated env aliases

**Acceptance:** `./bin/ipabox build ios` produces IPA for Groove AND a second test Expo app with only `.env` changes.

---

### M2 — Android on WSL (1 day)

- [ ] `scripts/provision-android.sh` — JDK 17, Android cmdline-tools, sdkmanager, licenses
- [ ] `recipes/expo/android.sh` — prebuild + gradle
- [ ] `scripts/host/build-android.sh` — sync, run recipe, copy artifact
- [ ] `ipabox provision android` + `ipabox build android`
- [ ] `ipabox doctor` checks `JAVA_HOME`, `ANDROID_HOME`
- [ ] Document unsigned APK install: `adb install`

**Acceptance:** `./bin/ipabox build android` with **no VM running** produces installable APK.

---

### M3 — macOS desktop on VM (~0.5 day)

- [ ] `recipes/expo/macos.sh`
- [ ] `ipabox build macos`
- [ ] Document Expo macOS module limitations

**Acceptance:** Unsigned `.app` in `artifacts/macos/` for an Expo app with macOS enabled.

---

### M4 — Windows host (2–3 days)

- [ ] `scripts/provision-windows.ps1` — detect/install VS Build Tools + Windows SDK
- [ ] `recipes/react-native-windows/build.ps1` (or Expo where applicable)
- [ ] `ipabox.ps1 build windows` — WSL CLI dispatches to PowerShell
- [ ] `ipabox doctor` cross-check from PowerShell for Windows toolchain

**Acceptance:** Local unsigned Windows build artifact on Windows 11 host.

---

### M5 — OSS polish

- [ ] Example app in docs (not Groove)
- [ ] `ipabox init` — scaffold `.env` from Expo project path (optional)
- [ ] Auto-detect IOS_SCHEME from `app.json` slug after prebuild (optional)
- [ ] GitHub issue templates, CONTRIBUTING.md
- [ ] Consider repo rename on publish

---

## 10. Unsigned iteration — document for users

| Platform | Free iteration install | Official route (out of scope) |
|----------|------------------------|-------------------------------|
| iOS | Sideloadly, AltStore, dev install | Apple Developer + TestFlight / App Store |
| Android | `adb install app-release.apk` | Play App Signing + Play Console |
| macOS | Run unsigned `.app` locally | Notarization + Developer ID |
| Windows | Local unsigned run | Authenticode + Microsoft Store |

---

## 11. What NOT to build (v1)

- Code signing, Fastlane Match, EAS Submit
- Android builds inside macOS VM
- Full “zero config any monorepo” auto-detection
- Replacing EAS cloud entirely (position as local iteration complement)
- Web as primary target
- Store upload automation

---

## 12. Legal & disclaimers (keep in README)

1. **Apple EULA:** macOS on non-Apple hardware — private local dev only.
2. **No signing by design** — not a bug; link to official store docs for production.
3. **Xcode version:** Sonoma VM requires Xcode **16.x** (e.g. 16.4), not 26.x.
4. **WSL distro:** Must use Ubuntu/Debian user distro, not `docker-desktop`.

---

## 13. Agent workflow (Cursor)

### Before any build

```bash
./bin/ipabox doctor --json
./bin/ipabox box status --json   # iOS/macOS only
```

### iOS build

```bash
./bin/ipabox box start
./bin/ipabox box wait
./bin/ipabox build ios --json
```

### Android build (after M2)

```bash
./bin/ipabox doctor --json
./bin/ipabox build android --json   # no VM needed
```

### On failure

```bash
./bin/ipabox box logs
./bin/ipabox box diagnose
```

### Key files for agents

| File | Purpose |
|------|---------|
| `bin/ipabox` | CLI entry |
| `scripts/common.sh` | Env loading, SSH helpers |
| `scripts/ipabox/lib.sh` | JSON status/doctor |
| `scripts/build-ios-local.sh` | iOS orchestrator (refactor to call recipes) |
| `scripts/guest/fix-xcode-components.sh` | iOS platform download |
| `docker/docker-compose.yml` | VM container |
| `.env.example` | User config template |

---

## 14. Reference: key technical constraints

### Xcode vs macOS in VM

| Xcode | Works on Sonoma VM? |
|-------|---------------------|
| 16.1 – 16.4 | Yes |
| 26.x | No (requires newer macOS) |

### iOS platform component

SDK headers alone are insufficient. Must run `xcodebuild -downloadPlatform iOS -buildVersion <version>` or install via Xcode GUI. See `fix-xcode-components.sh`.

### Sync excludes (keep)

When using `expo prebuild --clean`, exclude committed native dirs from sync:

- `node_modules/`, `ios/`, `android/`, `.expo/`, `.git/`

### Guest build script learnings (already in build-groove.sh)

- Set `LANG/LC_ALL=en_US.UTF-8` for CocoaPods over SSH
- Ephemeral `git init` if sync excludes `.git` (silences Expo warning)
- Run `fix-xcode-components.sh` before `xcodebuild`

---

## 15. Suggested first PR for dev agent

**Title:** M1 — De-Groove + parameterized Expo iOS recipe + artifact layout

**Scope:**

1. Implement M1 checklist (Section 9).
2. Do **not** break existing Groove `.env` (use aliases).
3. Do **not** start Android until iOS refactor is verified.
4. Update `AGENTS.md` to reference this document.

**Out of PR scope:** Android, Windows, repo rename, CLI rename to `buildbox`.

---

## 16. Open questions (for maintainer)

- [x] Final product name: **`local-build-box`** repo, **`ipabox`** CLI
- [x] Repo name on GitHub: **`local-build-box`**
- [ ] Include a minimal example Expo app in-repo vs docs-only?
- [ ] `box.yaml` in v1 or env-only first?

---

## Appendix A — Original PRD alignment

The original `PRD.md` focused on iOS-only Mac-free CI. This handoff **extends** that vision:

| Original PRD | Extended vision |
|--------------|-----------------|
| iOS `.ipa` local | + Android, macOS, Windows unsigned |
| Replace GitHub macOS minutes | + replace EAS for iteration |
| Fastlane / signing mentioned | **Removed from v1** — unsigned only |
| Cursor automation loop | **Kept** — `--json`, AGENTS.md, diagnose |

Update `PRD.md` or replace with link to this document when implementation starts.

---

## Appendix B — Glossary

| Term | Meaning |
|------|---------|
| Metro | JS bundler for React Native |
| prebuild | Expo generates `ios/` / `android/` from config |
| scheme | Xcode build target name |
| CocoaPods | iOS native dependency manager |
| Gradle | Android build system |
| IPA | iOS install package (zip of .app) |
| AAB | Android App Bundle (Play Store upload) |
| APK | Android install package (sideload) |
| Unsigned | Compiles without store signing; install via sideload/adb |
