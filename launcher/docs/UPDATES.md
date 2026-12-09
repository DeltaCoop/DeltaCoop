# DeltaCoop Launcher: the signed update manifest

How the launcher learns about versions, and how it checks what it downloads. The release procedure itself
(tags, workflows, signing, publishing) is in [`docs/RELEASING.md`](../../docs/RELEASING.md).

## How it works

The launcher reads one JSON manifest and the signature next to it:

```
https://raw.githubusercontent.com/DeltaCoop/DeltaCoop/main/release/manifest.json
https://raw.githubusercontent.com/DeltaCoop/DeltaCoop/main/release/manifest.json.sig
```

- **The manifest is only trusted when its signature verifies.** The signature is Ed25519 over the exact
  manifest bytes, hex-encoded. The public key is compiled into the launcher (build variable
  `DELTACOOP_UPDATE_PUBKEY`). An invalid or missing signature means the manifest is ignored.
- **Every download must match the manifest's `size` and `sha256`**, or it is deleted. Downloads resume after
  an interruption.
- **Nothing in a manifest is executed:**
  - a mod package goes through the same checks as a local zip (safe paths, no game files, required files
    present, the version read from the package must equal the manifest's);
  - a launcher update must be exactly the signed file.
- **Addresses must be HTTPS** (plain `http://127.0.0.1:<port>` / `localhost` is accepted for local tests).
- **The private key never leaves the maintainer's PC.** It is not in the repository, not in GitHub Actions
  secrets and not in any release. A compromised GitHub account can change the manifest file, but it cannot
  produce a valid signature, so launchers refuse the change.

### Caching and offline use

`%LOCALAPPDATA%\DeltaCoop\Launcher\cache\` keeps the last manifest that verified, its signature and the
server's ETag:

- each check sends `If-None-Match`; an unchanged manifest is answered with 304 and costs no download;
- if the server cannot be reached, or the new files do not verify (for example for a few minutes while a
  release is being published and GitHub still serves the old signature), the cached copy is verified again
  and used, and INSTALL says *Offline: showing the list saved …*;
- with no verified copy at all, nothing can be installed from the network (packages already on the PC still
  can).

The launcher checks once when it starts (CONFIG > *Check for updates on start*) and when the player asks.

### What the launcher shows

| | From |
|---|---|
| INSTALLED | `state.json` |
| LATEST STABLE | `stable.mod` (the newest stable release) |
| older stable versions | `stable.history` (collapsed) |
| beta versions | `dev.mod` + `dev.history` (collapsed, marked BETA) |
| SELECTED | the latest stable release until the player picks another |
| launcher update (HOME) | `<channel>.launcher`, when newer than the running launcher |

The main INSTALL command says what it will do with the selected version: **Install** (no copy yet),
**Update to** (newer), **Go back to** (older; the saves are kept), **Reinstall** (same version: a fresh copy).
A release whose `min_launcher` is newer than the running launcher is shown but cannot be installed until the
launcher is updated.

## Manifest format (`schema` 1)

```json
{
  "schema": 1,
  "stable": {
    "mod": { "version": "0.11.1",
             "url": "https://github.com/DeltaCoop/DeltaCoop/releases/download/mod-v0.11.1/DeltaCoop-0.11.1-package.zip",
             "size": 74867732, "sha256": "<64 hex>", "changelog": "plain text", "date": "2026-11-22",
             "min_launcher": "0.4.0", "game_build": "24484059" },
    "launcher": { "version": "0.4.0",
                  "url": "https://github.com/DeltaCoop/DeltaCoop/releases/download/launcher-v0.4.0/DeltaCoopLauncher.exe",
                  "size": 15000000, "sha256": "<64 hex>", "changelog": "", "date": "2026-12-09" },
    "history": [ /* older stable mod releases, newest first */ ]
  },
  "dev": { "mod": null, "launcher": null, "history": [] }
}
```

- `stable` / `dev`: the two channels. `dev` is shown as **Beta** in the launcher.
- `mod`: the current release of the channel; `history`: the earlier ones (the release tool moves the
  previous `mod` there automatically, up to 20).
- `min_launcher`: the oldest launcher that can install this package.
- `game_build`: the DELTARUNE Steam build the package was tested with. Advisory only; not enforced yet.
- Changelogs are plain text (never HTML).
- URLs point at the release assets of the tags `mod-v<version>` and `launcher-v<version>`. Those never change
  after publishing, so old launchers keep working.

## The maintainer tool: `dcl-release`

```
cd launcher/core
cargo run --release --bin dcl-release -- <command>
```

| Command | What it does |
|---|---|
| `keygen <dir>` | new key pair: `<dir>\update_private.key` (secret) and `update_public.key`. Refuses to overwrite. Prints only the public key. |
| `add <manifest> <stable\|dev> <mod\|launcher> <file> <url> <version> [--changelog <file>] [--date <yyyy-mm-dd>] [--min-launcher <v>] [--game-build <id>]` | adds or replaces an entry; size and SHA-256 are computed from `<file>` |
| `sign <manifest> <private.key>` | writes `<manifest>.sig` |
| `verify <manifest> <public.key>` | checks the signature |
| `check <manifest> <public.key> [<dir>]` | signature, format, and (with a folder) that every file the manifest names is there with the same size and SHA-256 |

Any change to `manifest.json` needs a new signature: sign last, then run `check`.

## Self-update

When `<channel>.launcher` is newer than the running launcher, HOME offers the update. The launcher then:
1. downloads the exe and verifies it;
2. starts it as a separate updater process and exits;
3. the updater renames the old exe to `.old`, copies itself into place, checks the hash and starts it;
4. the new launcher deletes `.old`.

If the copy fails, the updater restores the old exe.
