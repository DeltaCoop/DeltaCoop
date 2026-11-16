# Phase 1 PoC — Build & Install

Everything needed to build the sidecar, (optionally) apply the staged game patch,
and run a two-instance test. Written for one machine (loopback); two-machine steps
are at the end.

> ⚠️ Never modify the original `data.win`. Work on a **copy**. A verified backup of
> Chapter 1 is in `backups/chapter1/` with a SHA-256 manifest.

---

## 0. Prerequisites (all verified present on this machine)
- .NET 10 SDK (`dotnet`)
- UndertaleModTool (GUI) at `UndertaleModTool/UndertaleModTool.exe`
- DELTARUNE installed via Steam
- (later) Steam client running + `steam_appid.txt` containing `480`

## 1. Build the sidecar
```sh
cd src/sidecar
dotnet build -c Release
```
Output: `src/sidecar/bin/Release/net10.0/DeltaCoopSidecar.dll` (run via `dotnet`).

### Run the offline self-test (no game, no Steam) — proves the sync layer
```sh
dotnet run -c Release -- selftest all          # 12s per network profile
dotnet run -c Release -- selftest goodwan --long   # 10-minute simulated run
```
Expected: `ALL PROFILES PASSED`. See `docs/phase1/TEST_RESULTS.md`.

## 2. (STAGED) Patch a COPY of Chapter 1 `data.win`
This step modifies game resources — do it only after review.

1. Copy the game's chapter file to a working folder, e.g.:
   ```sh
   mkdir -p builds/poc
   cp "C:/Program Files (x86)/Steam/steamapps/common/DELTARUNE/chapter1_windows/data.win" builds/poc/data.win
   ```
2. Open **UndertaleModTool** → `File > Open` → `builds/poc/data.win`.
3. (Optional, helpful) Run the bundled `UTDR Scripts/Debug.csx` and
   `UTDR Scripts/DisableDogcheck.csx` so you can warp to any room for testing.
4. Run our patch: `Scripts > Run other script…` → `scripts/phase1_apply_mp.csx`.
   - It imports the GML (creating `obj_mp_net` + `obj_mp_remote`), marks the net
     manager persistent, and places it in a test room.
   - **Review the `TEST_ROOM` variable** in the script first; set it to a known
     Chapter-1 overworld room name (inspect room names in UMT).
5. `File > Save As` → overwrite `builds/poc/data.win` (NOT the original).

> The patch is **staged**: nothing is applied automatically. The one runtime
> unknown it validates is whether `network_*` + the Async Networking event work in
> the injected build (research/PHASE1_STEP1_FINDINGS.md §5). If the import fails on
> those, fall back to the native-extension transport (documented, Phase 1b).

## 3. Lay out a PoC instance
For each of the two instances, create a folder containing:
```
<instance>/
  DELTARUNE.exe            (copied from the install)
  data.win                 (your PATCHED copy)
  chapterN_windows\...      (as needed by the launcher)   [see note]
  DeltaCoopSidecar.dll + runtime (dotnet publish output)
  mp_config.txt            (one line: the sidecar game-link port)
```
`mp_config.txt` contents:
- Instance A (host): `27060`
- Instance B (client): `27061`

> NOTE on the launcher: DELTARUNE boots chapters via the root `DELTARUNE.exe`.
> For the PoC you may run the chapter data directly with a GameMaker runner, or
> launch via the normal game and reach the patched room. Exact launch wiring is a
> Phase-1 validation task (documented in the report's Known Limitations).

## 4. Run two instances on ONE machine (loopback)
Open two terminals:
```sh
# Terminal 1 — HOST sidecar
dotnet run -c Release --project src/sidecar -- host --peer-port 27050 --game-port 27060

# Terminal 2 — CLIENT sidecar (connects to host over loopback UDP for now)
dotnet run -c Release --project src/sidecar -- join --host 127.0.0.1 --peer-port 27050 --game-port 27061
```
Then launch both game instances (A with `mp_config.txt`=27060, B=27061). Each game
talks to its own sidecar; the two sidecars relay to each other.

Expected: each window shows the other player's character moving, with the PoC HUD
(top-left) showing `remotes: 1`.

## 5. Two machines over the internet (Steam) — later step
1. Add the Facepunch.Steamworks transport (replaces `UdpTransport` with
   `SteamP2PTransport`, same `ITransport`). Build with the `DELTACOOP_STEAM`
   constant.
2. Put `steam_appid.txt` (`480`) beside the sidecar; Steam must be running.
3. Host creates a lobby; client joins via lobby id / invite. The peer transport is
   Steam P2P instead of loopback UDP. Game↔sidecar wiring is unchanged.

## Restore / uninstall
- Delete the patched `builds/poc/` copy. The real game is untouched.
- If you ever patched in place by mistake, restore from
  `backups/chapter1/data.win.orig_*` (verify against the manifest SHA-256).
