# Two-Machine Steam P2P Test — procedure & evidence checklist

This is the final Phase 1 validation: **two separate machines, two separate Steam
accounts, each owning DELTARUNE, demonstrating synchronized player movement over
Steam P2P.** Until this passes, the two-client demo is NOT claimed (loopback on one
machine was demonstrated; real Steam/two-machine was not).

Use the friend package: `builds/friend/DeltaCoop-Friend.zip`
(launcher `DeltaCoop-Start.ps1`, guides `HOST.md` / `JOIN.md`). This document is the
tester-facing checklist that says what to run and **what to capture** so the result
is verifiable, not just "it looked like it worked".

---

## 0. Preconditions (both machines)

- Windows 64-bit, **Steam running and logged in** (two *different* accounts).
- DELTARUNE owned and installed via Steam, launched at least once.
- The package extracted to a writable folder (e.g. `C:\DeltaCoop`).
- Same package build on both machines (don't mix versions — protocol is versioned
  and a mismatch is rejected by design).

Note on AppID: the **sidecar** uses Steam test app **480 (Spacewar)** for the P2P
lobby; the **game copy** authenticates as real DELTARUNE (**1671210**), which each
player owns. Different machines, so the loopback game↔sidecar port (default 27060)
can be identical on both.

---

## 1. Run it

**Host machine:**
```powershell
powershell -ExecutionPolicy Bypass -File .\DeltaCoop-Start.ps1 -Role host
```
Wait for the green banner and copy the **LOBBY ID**. Send it to the other player.

**Join machine (with the host's id):**
```powershell
powershell -ExecutionPolicy Bypass -File .\DeltaCoop-Start.ps1 -Role join -Lobby <LOBBY-ID>
```

Each game auto-warps into `room_krisroom` after ~2–3 s (or press **M**). Walk around
with the arrow keys for **at least 10 minutes** (the stability target).

---

## 2. What PASS looks like (capture ALL of these)

A result is only a pass if every item below is evidenced. Collect them from **both**
machines.

| # | Evidence | Where to get it | What proves it |
|---|----------|-----------------|----------------|
| 1 | `LOBBY CREATED id=<n>` (host) and `JOINED lobby <n>; host(peer)=<steamid>` (join) | `work\logs\sidecar_*.out.log` on each machine | Steam lobby + peer resolution worked |
| 2 | `Steam initialized as <name> (<steamid>)` with **two different** names/ids | each `work\logs\sidecar_*.out.log` | Two real, distinct Steam accounts |
| 3 | Handshake: `peer <id> joined` in the log; in-game HUD shows `local id:1` (host) / `local id:2` (client) | sidecar log + top-left HUD | Session established over Steam, not loopback |
| 4 | HUD shows **`remotes:1`** on BOTH games once both are in the room | top-left HUD, screenshot | Each client sees exactly one remote player |
| 5 | A remote avatar with a **`P<id>` nametag** visible in-world on both screens | screenshot / short clip | Remote player is rendered by the game (not an overlay) |
| 6 | **Movement sync:** move on A → the `P1` avatar moves on B, and vice-versa | screen recording of BOTH screens (or side-by-side) | The actual Phase 1 goal — synchronized movement |
| 7 | `GAME STATE recv #1..#5: pos=(x,y) room=<n>` with the x/y **changing** across the lines | `work\logs\sidecar_*.out.log` | Local game→sidecar relay; moving positions = real movement |
| 8 | Smooth remote motion (no teleport/rubber-banding) over ~10 min | observation + recording | Interpolation holds at real internet RTT |
| 9 | No disconnect for ≥10 min (no `peer <id> left: Timeout` / `remote <id> TIMED OUT` in logs) | sidecar logs | Stability target met |

**Minimum artifact set to archive:**
- `work\logs\sidecar_*.out.log` and `work\logs\sidecar_*.err.log` from **both** machines
  (timestamped — a new pair per run, so earlier runs are preserved).
- One screenshot per machine showing the HUD (`local id`, `remotes:1`) + the remote
  `P<id>` avatar.
- One screen recording (ideally both screens at once, or two synced clips) showing a
  movement on one machine reflected on the other — this is item #6, the decisive one.
- A note on observed latency/smoothness at real internet RTT (this build does not
  print live RTT — the offline selftest reports `measured RTT`; here, judge by how
  closely the remote avatar tracks and whether it rubber-bands).

Save them under `docs/phase1/evidence/two_machine_<date>/` (gitignored — they may
contain Steam names; keep personal data out of commits, store summaries only).

---

## 3. If it fails — triage by symptom

| Symptom | Likely cause | Check / fix |
|---------|--------------|-------------|
| Host never prints a LOBBY ID | Steam not running / not logged in, or wrong `steam_api64.dll` | `work\logs\sidecar_*.err.log`; confirm Steam is up. The bundled dll is a third-party flat-API redistributable — Valve's own game dll would throw `EntryPointNotFoundException` (`SteamAPI_ISteamClient_GetISteamGameSearch`) |
| `EntryPointNotFoundException` in err log | wrong `steam_api64.dll` got onto the machine | use the one shipped in `sidecar\`; don't overwrite it with a Valve game's copy |
| Join sidecar logs `joining lobby ...` forever | bad/stale LOBBY ID, or host already exited | re-copy the exact id; host must stay running (don't close its PowerShell) |
| Both in-game but HUD stays `remotes:0` | sidecars connected but no game↔sidecar link | confirm each game launched with `DELTACOOP_PORT` (the script sets it); check `GAME CONNECTED` appears in each sidecar log |
| `version mismatch` / `Reject` in log | package builds differ between machines | ship the **same** zip to both |
| Avatar appears but jitters/teleports badly | high loss/RTT or NAT relay issues | note RTT from host log; this is the case for the `ISteamNetworkingSockets`/SDR upgrade (see below) |
| Game crashes on boot | run folder missing chapter assets | shouldn't happen via the script (it copies the full `chapter1_windows`); if hand-run, include `lang/` + audio |

---

## 4. Known limitation this test is probing

The transport uses the classic `ISteamNetworking` P2P API (simple, stable, but older
NAT traversal). If two machines on hard NATs can't connect, or motion is rough at
real RTT, that is the signal to move the transport to `ISteamNetworkingSockets` + SDR
(relay + reliability lanes) behind the same `ITransport` — no gameplay changes. Record
the NAT type / network setup (same LAN, home↔home, CGNAT, etc.) with the result so
this decision is data-driven.

---

## 5. Reporting the result

On PASS, update `docs/phase1/RUNTIME_VALIDATION.md` and `CHANGELOG.md` with: date,
both Steam display names (or "two distinct accounts"), network setup, measured RTT,
session length, and links to the archived evidence. Only then is the Phase 1 success
criterion — *"two separate clients have actually demonstrated synchronized player
movement"* — met for the Steam/two-machine path.
