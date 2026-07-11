# PRD — Local Build Box

> **Superseded by:** [`docs/DEV-AGENT-HANDOFF.md`](docs/DEV-AGENT-HANDOFF.md) for current vision, milestones, and agent workflow.

## Original goal (achieved)

Replace GitHub Actions macOS minutes with a **local, Mac-free unsigned iOS IPA pipeline** on Windows 11 + WSL2 + Docker (`sickcodes/docker-osx`).

**Status (Jul 2026):** Verified — Groove (Expo SDK 54) builds to `artifacts/groove-unsigned-latest.ipa`.

## Extended vision

Evolve into an **open-source local build box** for unsigned iteration on iOS, Android, macOS, and Windows before store/cloud pipelines. See the handoff doc for architecture, milestones (M1–M5), and naming (`local-build-box` repo, `ipabox` CLI).

## Quick start

```bash
cd /mnt/c/dev/local-build-box
./bin/ipabox box start && ./bin/ipabox box wait && ./bin/ipabox build
```
