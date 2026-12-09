# Changelog

All notable changes to DeltaCoop are documented here.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

### 2026-12-09 — Public distribution: launcher 0.4.0, mod 0.11.1 on GitHub Releases
- The **DeltaCoop Launcher** (`launcher/`) is now the way to install DeltaCoop: it reads the signed update
  manifest `release/manifest.json`, downloads the selected version from GitHub Releases, verifies it and
  installs it into its own copy of the game. Release process: `docs/RELEASING.md`.
- **0.11.1** is the first mod version published as a release (`mod-v0.11.1`). It is the build that was played
  between two PCs on 2026-11-22. Everything between 0.7.1 and 0.11.1 (shared battles and puzzles, stores,
  host-led fights, followers, the F3 overlay, the 0.11.1 glow-puzzle fix) is described in `ROADMAP.md`,
  `docs/DEV_PROGRESS.md` and the playtest reports `docs/PLAYTEST_*.md`.
- GitHub Actions: CI for pull requests (headless checks, package build), draft releases for `mod-v*` and
  `launcher-v*` tags.

### 2026-11-18 — Fixes from the first two-PC Steam playtest (v0.7.1)
Analysis, screenshots and root causes: `docs/PLAYTEST_2026-11-17.md`.
- **Empty text boxes** (mirror box drawn over its own text and portrait) fixed.
- **Story presence separated from lobby ownership**: a player whose character is not in the save's party
  watches until the story adds the character; nothing in the save or story is changed.
- **Synchronized story events**: the host coordinates scenes; every game runs its own copy from the same
  start (same checked object / same spot), holds shared-state updates meanwhile, and nobody moves on before
  all finished. Fixes a duplicate `scr_getchar` (party 1,2,2) found while testing.
- **Legend / intros** played by the host and replayed in the guests' games.
- **Crashes fixed**: following into a room without the announced entrance marker (`obj_markerA`); the
  Lancer chase `charinstance[3]` error (shared Kris HP hit from every game).
- Dialogue page barrier, catch-up after a dropped connection, repeated identical lines.
- Hooks fall back to the original behaviour on errors; game log lines in the sidecar log.
- Peer protocol v7. Test sidecar latency/jitter simulation; the rig reads GameMaker error dialogs.
- **Tested only on one PC (loopback, plus simulated latency).** Not re-tested between two PCs over Steam.

### 2026-11-18 — Cooperative play (v0.7)
- **Audit** of the original input, text, choice, door, collision, battle (menu, attack bars, Rude Buster,
  soul, damage, enemy turn), equipment and inventory code; every hook point listed in `docs/COOP_GAMEPLAY.md`.
- **Input gate**: one place right after the game reads the keyboard decides whose presses count; every
  system feeds the original code with the deciding player's presses.
- **Cooperative exits**: walking into a door proposes it; the party gathers, confirms (Z/X), walking away
  withdraws only your confirmation; the host's GO runs the door's own transition in every game. AFK marker.
  Story transitions keep the host-ordered follow.
- **Shared dialogue**: only the Kris player (else the host) advances text; dialogues one game runs are
  mirrored with the game's own text box; choices synced; optional party votes (majority, tie → Kris).
- **Shared battles (Chapter 1 tested)**: one battle for everyone; each player commands their own character
  (unplayed characters → Kris); own attack bar; Rude Buster timed by Susie's player; colored souls; synced
  randomness, TP and a host checkpoint; DEFEND for absent players; catch-up after a reconnect.
- **Inventory/equipment**: compare-and-swap item changes (no duplicates or lost pick-ups); the original EQUIP
  menu limited to your own character.
- **Presence**: status, HUD player list, markers, "!" over checked objects; personal visual settings stored
  by the sidecar outside the save folder (F2 → SETTINGS); host options in the lobby and F2.
- **Ready check** before scripted battles (host option); general ready API for mods (API version 2).
- **Fixed**: Susie/Ralsei/Noelle drawn with their feet below the collision box ("walking on walls") — now
  aligned like the game's own followers; v0.6 room auto-teleport replaced by cooperative exits.
- **Robustness**: DeltaCoop code runs inside try/catch — an error is logged, the game continues.
- **Peer protocol v6** (game messages changed; v0.6 and v0.7 players cannot join each other).
- **Tests**: 13 scenarios with up to three real game instances (`tools/coop_scenarios.py`) plus the v0.6
  ones; the game saves its own frame for UI checks (`shot:`). **Not yet:** two machines over Steam with v0.7;
  cooperative battles in Chapters 2–5.

### 2026-11-17 — Co-op architecture overhaul (v0.6)
- **Research:** decompiled the launcher, Chapter 1, the local-multiplayer reference (its xdelta applied
  to a copy with a new VCDIFF decoder) and read the network reference's sources; findings in
  `docs/RESEARCH_COMPARISON.md`.
- **Sidecar v5:** peer-addressed transports, 4-player star, reliable ordered channel, host-authoritative
  lobby (4 character slots, empty slot, ready, start), opaque game messages, reconnect into the same
  character. 9 offline session tests.
- **Game layer:** real character ownership (own sprites on the player object, puppets, hidden owned
  followers), host-authoritative shared state (the save-file variable set), in-memory snapshot,
  room follow, guest save protection, equipment permission, mod API v1, in-game panel (F2).
- **Lobby in the original chapter-select screen** with chapter/save selection; chapter launch for all.
- **Installer** with backups outside the Steam folder + manifest + uninstall; package builder with a
  game-file scan; applied to Chapters 1–5.
- **Fixed:** half-size remote players in the Dark World (the interpolator dropped the scale fields),
  label offset (fixed distance above the sprite's top), protocol-version log spam (once per peer),
  per-second ready log spam; the debug room-warp key (M) is gone (test-script only now).
- **Removed/superseded:** the Phase 1 2-player `NetSession`, `steamhost/steamjoin/steammenu` flows and
  the F2 host/join overlay logic (replaced by the lobby + session panel); old `builds/friend` package.
- **Tested by running** (details and the full matrix in `docs/BUILD_AND_TEST.md`): 22-check core
  scenario and 10-check lobby scenario on two real Chapter 1 instances; 7-check smoke on Chapters 2–5;
  installer round-trip; real install + Steam lobby creation. **Not yet:** two machines with this build,
  shared cutscenes, shared battles, local co-op.

### 2026-11-16 — Lobby menu (Step A), invitations (Step B), saves research (Step C)
- **Step A — in-game lobby menu (F2).** Host/join is chosen in the game, not on the
  command line; both players run the same launcher. New sidecar `steammenu` mode hosts/
  joins a Steam lobby on runtime request; game<->sidecar gains CREATE/JOIN/SETREADY +
  a lobby-state push (id as a decimal STRING — a 64-bit Steam id exceeds GM precision).
  Peer protocol v4 adds persona names + readiness. Host auto-copies the lobby id to the
  clipboard. Verified by running: clipboard works; a real lobby is hosted from the menu;
  the menu + player list render without crashing. Not verified: two-machine join, keypresses.
- **Step B — invitations.** Verified by running that the Steam overlay cannot work from
  the sidecar (`IsOverlayEnabled()=False`). Implemented the overlay-free fallback: online-
  friends list in the menu + invite by SteamID (`InviteUserToLobby`) + auto-join on an
  accepted invite. `docs/phase1/STEAM_INVITES.md` documents the AppID-480 limits. Not
  verified: a real invite/accept across two accounts.
- **Step C — research only (no code):** `docs/phase1/SAVES_AND_PARTY.md` — verified save
  format/field order, party roster in `global.char[0..2]` (Susie=2/Ralsei=3 as
  `obj_caterpillarchara` followers), and a proposed memory-only host->guest slot transfer
  that never writes to the guest's disk. No save was read or written.

### 2026-11-16 — Phase 1: remote-player visual fixes (confirmed by decompilation)
- Added a read-only `decompile` mode to `tools/patcher` (Underanalyzer) and used it to
  confirm each fix against the real game before changing anything:
  - `obj_mainchara` Create sets `image_xscale/yscale = 2` **only in the dark world**
    (`darkmode == global.darkzone`), default `1` otherwise, and draws via
    `draw_sprite_ext(..., image_xscale, image_yscale, ...)`.
  - `scr_depth()` = `depth = 100000 - ((y*10) + (sprite_height*10))`.
- **Size:** `PlayerState` now carries `image_xscale/image_yscale` (protocol **v3**,
  32-byte state); the game sends the live scale and `obj_mp_remote` draws at it, so
  the remote is the correct size in both worlds (was half-size in the dark world).
- **Depth:** `obj_mp_remote` now uses DELTARUNE's exact `scr_depth` formula (scaled
  sprite height) instead of `depth = -y`, so remotes occlude with scenery like the
  local player instead of drawing on top of everything.
- **HUD:** hidden by default, toggled with **F3**; drawn relative to the current GUI
  dimensions (scaled by `gui_height/480`) so it no longer depends on the GUI scale;
  the `P<id>` nametag is offset by the scaled sprite height so it clears the sprite.
- Runtime-verified on one patched instance: boots with no error, Create/Step/Async/
  Draw-GUI all run, `GAME STATE recv #1..#5` confirms the new 32-byte state path.
  NOT yet verified by running: the actual on-screen size/depth/nametag/F3/HUD-scale
  and two-machine play (needs a second player + the dark world).
- Friend package rebuilt & re-scanned (399 entries, no game files).

### 2026-11-16 — Phase 1: handshake idempotency + friend-package robustness
- **Fixed the first two-machine-test bug:** the host assigned a *new* player id to
  every re-sent HELLO (the Steam client resends until WELCOME arrives), handing out
  ids 2,3,…,14. HELLO now carries a stable **u64 client token** (the client's SteamID
  over Steam); the host maps token→id so repeat HELLOs get the **same** id and a
  re-WELCOME, never a new one. Protocol bumped to **v2**. New `idemtest` command
  proves it (10 HELLOs → 1 id); `selftest`/`linktest` still pass.
- Sidecar now logs the **first 5 `GAME STATE recv #n: pos=(x,y)` lines** in both UDP
  and Steam modes (movement is visible as the positions change). Steam mode also now
  logs `GAME CONNECTED` and `peer joined`.
- `DeltaCoop-Start.ps1`: before each run it **stops leftover `DeltaCoopSidecar.exe`
  and the work-folder game copy** (never the friend's normally-launched DELTARUNE),
  gives a clear error if `work\` is locked, and writes **timestamped** sidecar logs
  (`work\logs\sidecar_<role>_<stamp>.{out,err}.log`) so runs no longer overwrite each
  other.
- Friend package rebuilt (`builds/friend/DeltaCoop-Friend.zip`); re-verified the zip
  contains **no game files** (399 entries).

### 2026-11-16 — Phase 1: PoC achieved + Steam transport implemented
- **Two-instance PoC achieved (loopback):** two patched DELTARUNE processes + a
  host/client sidecar each, both warped into `room_krisroom`, each rendering the
  other player in-world (`obj_mp_remote`, HUD `remotes:1`, `P1` nametag). Verified
  by screenshots + both sidecar logs (`GAME STATE recv pos=(246,97)`).
- Fixes found by running: `global.hp` is an array (coerce state to numbers);
  `network_send_udp` prepends a 12-byte GM header (strip in GameBridge).
- Added a debug warp (`DELTACOOP_AUTOWARP` env / `M` key) into an overworld room.
- **Steam P2P transport implemented** (`src/sidecar/Steam/SteamNet.cs`,
  Steamworks.NET 2024.8.0): `SteamManager` (lobby create/join, peer resolution) +
  `SteamP2PTransport : ITransport`; `steamhost`/`steamjoin` commands. **Steam init +
  lobby creation validated live on AppID 480.** Two-machine P2P exchange still
  needs a second machine. Gotcha documented: use a third-party redistributable
  `steam_api64.dll` (Valve's game builds lack the flat API). See
  `docs/phase1/STEAM_SETUP.md`.

### 2026-11-16 — Phase 1: Runtime validation (patch applied to a copy & run live)
- Built a headless patcher (`tools/patcher`) and applied the MP patch to a COPY of
  Chapter 1; ran the real game from `builds/poc/smoke/` (full chapter payload).
- **Validated in-game:** patched DELTARUNE boots and runs; `obj_mp_net` spawns at
  boot via `obj_gamecontroller`; `network_create_socket`/`network_send_udp` execute
  at runtime; sidecar received the game packet (`GAME CONNECTED`); Async Networking
  event works (HUD shows `local id:1` after `WELCOME`); PoC HUD renders live. The
  critical unknown (GM `network_*`/Async in a patched build) is resolved: **yes**.
- **Fixed two bugs found by running it:** (1) run folder needs full chapter assets
  (`lang/` etc.) or DELTARUNE's localization init crashes; (2) this game's GML
  compiler doesn't support the `[? ]` ds_map accessor — switched to
  `ds_map_find_value`/`ds_map_replace`.
- Spawn point changed to `obj_gamecontroller` Create (boot, persistent).
- Still outstanding: two instances in a gameplay room seeing each other; Steam
  transport; second machine. See `docs/phase1/RUNTIME_VALIDATION.md`.

### 2026-11-16 — Phase 1: Proof-of-Concept foundations
- **Step 1 (uncertainties resolved):** MSVC C++ Build Tools + .NET 10 SDK present;
  Facepunch.Steamworks (NuGet) avoids the gated SDK download; sidecar path needs
  only GM built-in `network_*` (avoids native-extension injection for the PoC);
  UMT `ImportGML` auto-creates objects/events. See `research/PHASE1_STEP1_FINDINGS.md`.
- **Decision (user):** C# sidecar transport; loopback first then Facepunch; patch
  backed-up + staged (apply after review); single-machine testing.
- **Networking core (built + tested):** versioned binary protocol, `NetSession`
  (handshake, player registry, RTT, timeout disconnect), snapshot interpolation,
  in-memory + UDP transports, localhost game-link bridge. `src/sidecar/`.
- **Self-test PASSES** on perfect/lan/goodwan/poorwan incl. a 10-minute simulated
  run (0 packets rejected). Real metrics in `docs/phase1/TEST_RESULTS.md`.
- **Game-side GML (written, not yet validated in-game):** `obj_mp_net`
  (Create/Step/Async-68/Destroy/HUD), `obj_mp_remote` (Create/Step/Draw).
- **Staged patch** `scripts/phase1_apply_mp.csx` (imports GML, makes net manager
  persistent, places a test instance) — NOT applied.
- **Backup:** Chapter 1 `data.win` copied to `backups/chapter1/` with SHA-256 manifest.
- Phase 1 docs: build/install, as-built network architecture, test results, report.
- **Not claimed:** no two-client end-to-end demo yet (gated on patch approval,
  Steam transport, second machine).

## [Earlier] — Phase 0: Research

### 2026-11-16 — Project inception & technical audit
- Initialized project structure, Git, and `.gitignore` (blocks copyrighted
  game content, saves, and tool binaries from the repo).
- **Environment audit (verified):**
  - DELTARUNE installed via Steam (AppID 1671210, build 24484059).
  - Game ships a launcher `data.win` + five chapter `data.win` files
    (chapters 1–5), all **bytecode version 17 (GameMaker Studio 2.3+)**.
  - Chapter 5 already ships GameMaker native extension DLLs.
  - UndertaleModTool (GUI, Underanalyzer), GameMaker LTS 2026, Python 3.14,
    Git 2.55, VS Code all available.
- **Reverse-engineering groundwork:**
  - Wrote a standalone Python `data.win` (FORM/IFF) parser (`tools/winparse.py`)
    that dumps GEN8 version, chunk table, and object/script/room names without
    requiring UndertaleModTool's CLI.
  - Inventoried key objects: `obj_mainchara`, `obj_heroparent`/`obj_hero*`,
    `obj_caterpillarchara`, `obj_heart` (SOUL), `obj_battlecontroller`,
    `obj_bulletparent`, `obj_monsterparent`.
  - Mapped save system: `scr_save`/`scr_load`/`scr_saveprocess`, line-based
    positional save files at `%LOCALAPPDATA%\DELTARUNE\filechN_slot`, global
    `dr.ini`, Steam autocloud.
- Authored README, ROADMAP, and the Phase-0 research document set.
