# Releasing DeltaCoop and the launcher

The mod and the launcher have **separate version numbers and separate releases** in this repository:

| | Mod | Launcher |
|---|---|---|
| Version lives in | `src/game/common/gml_GlobalScript_scr_mp_core.gml` (`global.mp_version`) | `launcher/app/Cargo.toml` and `launcher/core/Cargo.toml` |
| Stable tag | `mod-v0.13.0` | `launcher-v0.5.0` |
| Beta tag | `mod-v0.13.0-beta.1` (pre-release) | `launcher-v0.5.0-beta.1` (pre-release) |
| Release title | `DeltaCoop 0.13.0 (mod package)` | `DeltaCoop Launcher 0.5.0` |
| Assets | `DeltaCoop-0.13.0-package.zip`, `SHA256SUMS.txt` | `DeltaCoopLauncher.exe` (always this name), `SHA256SUMS.txt` |
| GitHub "Latest" | **never** | stable releases: **always** |
| Built by | `.github/workflows/mod-release.yml` | `.github/workflows/launcher-release.yml` |

**Why only the launcher is "Latest":** the README links to
`https://github.com/DeltaCoop/DeltaCoop/releases/latest/download/DeltaCoopLauncher.exe`. That link follows
GitHub's Latest release, so Latest must always be a stable launcher release. If a mod release is ever
published as Latest by mistake, `.github/workflows/keep-launcher-latest.yml` marks the newest stable launcher
release as Latest again.

**Players never need the release page.** The launcher learns about new versions from the signed manifest
`release/manifest.json` (format: [`launcher/docs/UPDATES.md`](../launcher/docs/UPDATES.md)).

## The signing key

- One Ed25519 key pair. The **public** key is built into the launcher (repository variable
  `DELTACOOP_UPDATE_PUBKEY`, Settings → Secrets and variables → Actions → *Variables*).
- The **private** key (`update_private.key`) stays on the maintainer's PC, outside any repository and
  synced folder, with a second copy offline (USB stick, password manager). It is never committed, never put
  into Actions secrets, never attached to a release and never pasted anywhere.
- If it is lost, no update can be signed any more: a new key means a new launcher that players must download
  by hand. If it leaks, make a new key, release a launcher with the new public key, and tell players.

## A release, step by step

### 1. Prepare

- Mod: set `global.mp_version` to the new version, update `CHANGELOG.md`, and test (see
  `docs/BUILD_AND_TEST.md`; be exact in the notes about what was tested how).
- Launcher: set `version` in both `Cargo.toml` files.
- Optional: write release notes as `release/notes/<tag>.md` (otherwise `release/notes/mod-default.md` or
  `launcher-default.md` is used; `{VERSION}` is replaced).
- Commit and push to `main`.

### 2. Tag: GitHub Actions builds a draft

```
git tag mod-v0.13.0        && git push origin mod-v0.13.0
git tag launcher-v0.5.0    && git push origin launcher-v0.5.0
```

Each workflow checks that the tag matches the version in the code, runs the tests, builds, writes
`SHA256SUMS.txt`, and creates a **draft** release with the assets (the build is also kept as the run's
artifact). Nothing is public yet. If a release for the tag already exists, the workflow changes nothing.

### 3. Add the release to the manifest and sign it (on your PC)

Download the draft's assets (or the run's artifact) into a folder, then:

```
cd launcher/core
set REL=cargo run --release --bin dcl-release --
set M=..\..\release\manifest.json
set KEY=%USERPROFILE%\DeltaCoop-signing-key

%REL% add %M% stable mod      <dir>\DeltaCoop-0.13.0-package.zip https://github.com/DeltaCoop/DeltaCoop/releases/download/mod-v0.13.0/DeltaCoop-0.13.0-package.zip 0.13.0 --changelog <notes.txt> --date 2026-12-31 --min-launcher 0.4.0 --game-build <steam build>
%REL% add %M% stable launcher <dir>\DeltaCoopLauncher.exe https://github.com/DeltaCoop/DeltaCoop/releases/download/launcher-v0.5.0/DeltaCoopLauncher.exe 0.5.0 --date 2026-12-31
%REL% sign  %M% %KEY%\update_private.key
%REL% check %M% %KEY%\update_public.key <dir>
```

Use `dev` instead of `stable` for betas. `check` must say `[file matches]` for the files you add: the
manifest must describe exactly the files in the release.

### 4. Publish, in this order

1. **Publish the draft release(s)** on GitHub (Releases → the draft → *Edit* → *Publish release*).
   - Mod release: **untick "Set as the latest release"**.
   - Stable launcher release: **tick "Set as the latest release"**.
   - Betas: keep *Set as a pre-release* ticked.
2. **Then commit and push `release/manifest.json` and `release/manifest.json.sig` together** (one commit).
   Launchers see the new version within a few minutes (GitHub caches raw files for about 5 minutes; in that
   window a launcher may get the new manifest with the old signature, refuse it and keep using its cached list).

Publishing the release first matters: the manifest must never point at a file that is not downloadable yet.

### 5. Check

- `https://github.com/DeltaCoop/DeltaCoop/releases/latest` shows the launcher release.
- A launcher on another PC lists the new version on INSTALL (*Check for new versions*).

## Removing a broken release

Do not delete published files that the manifest names. Instead release a fixed version, or move the
broken one out of the manifest (edit `release/manifest.json`: remove the entry from `mod`/`history`, then
`sign` and `check` again) and commit. Launchers that already installed it can go back with CONFIG → Rollback.
