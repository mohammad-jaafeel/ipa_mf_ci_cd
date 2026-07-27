# PRD — Local Build Box

> **Source of truth:** [`docs/DEV-AGENT-HANDOFF.md`](docs/DEV-AGENT-HANDOFF.md) for vision, milestones, and agent workflow.  
> **Operator docs:** [`README.md`](README.md), [`AGENTS.md`](AGENTS.md).

## Original goal (achieved)

Replace GitHub Actions macOS minutes with a **local, Mac-free unsigned iOS IPA pipeline** on Windows 11 + WSL2 + Docker (`sickcodes/docker-osx`).

**Status (Jul 2026):**
- **iOS:** Verified — Expo SDK 54 → `artifacts/ios/{slug}-unsigned-latest.ipa`
- **Android:** Verified — WSL (no VM) → `artifacts/android/{slug}-release-latest.apk`
- **Config:** `APP_*` env vars; deprecated `GROOVY_*` aliases still work

## Extended vision

Open-source **local build box** for unsigned iteration on iOS, Android, macOS, and Windows before store/cloud pipelines.

| Milestone | Status |
|-----------|--------|
| M1 de-Groove + iOS recipes | **Done** |
| M2 Android on WSL | **Done** |
| M3 macOS desktop | Next |
| M4 Windows host | Planned |
| M5 OSS polish | Planned |

## Quick start

```bash
cd /mnt/c/dev/local-build-box

# iOS
./bin/ipabox box start && ./bin/ipabox box wait && ./bin/ipabox build ios --json

# Android (no VM)
./bin/ipabox provision android   # once
./bin/ipabox build android --json
adb install artifacts/android/groove-release-latest.apk
```
