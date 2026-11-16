# Phase 1 — Proof of Concept: Report

## 1. Objective vs. status
**Objective:** two separate DELTARUNE instances, Steam-connected, controlling their
own characters, seeing each other move smoothly with independent cameras, stable
for 10+ minutes.

**Status: SUBSTANTIALLY VALIDATED — the patch was applied to a copy and run live;
the game-side networking works in-game. The final two-instance "see each other
move" demo is the one remaining piece.** Per instruction, full success is **not**
claimed until two clients demonstrate synchronized movement.

**Runtime validation achieved (2026-11-16, see `RUNTIME_VALIDATION.md`):** patched
DELTARUNE boots and runs; `obj_mp_net` spawns at boot; `network_create_socket` /
`network_send_udp` execute at runtime; the sidecar received the game's packet
(`GAME CONNECTED`); the Async Networking event works (HUD shows `local id:1` after
receiving `WELCOME`); the PoC HUD renders over the running game. The Phase-0/1
critical unknown (does GM `network_*` + Async work in a UMT-patched DELTARUNE) is
**resolved: yes.** Two GML bugs were found and fixed by actually running it.

## 2. What was decided (Step 1)
- **Transport: C# sidecar** (your choice), transport-agnostic protocol.
- **Loopback first**, Facepunch.Steamworks added after.
- **Game patch: backed up + staged**, applied only after your review.
- **One machine** → loopback testing + documented two-machine path.

Key Step-1 findings (see `research/PHASE1_STEP1_FINDINGS.md`):
- MSVC C++ Build Tools **and** .NET 10 SDK are present.
- Steamworks SDK absent, but **Facepunch.Steamworks (NuGet)** avoids the gated
  manual download for the sidecar path.
- The sidecar path needs only GM **built-in `network_*`** functions — it avoids the
  risky native-extension injection (R-3) for the PoC.
- UMT patching via `ImportGML` auto-creates objects/events from code-entry names.

## 3. What was built (and its state)
| Component | Location | State |
|---|---|---|
| Versioned peer protocol | `src/sidecar/Protocol/` | ✅ built, tested |
| NetSession (handshake, registry, RTT, timeout) | `src/sidecar/Session/NetSession.cs` | ✅ built, tested |
| Snapshot interpolation | `src/sidecar/Session/SnapshotInterpolator.cs` | ✅ built, tested |
| In-memory + UDP transports | `src/sidecar/Transport/` | ✅ built; UDP not yet live-tested with game |
| Game-link bridge (loopback UDP) | `src/sidecar/GameLink/GameBridge.cs` | ✅ built; ⏳ needs game |
| Self-test harness | `src/sidecar/Session/SelfTest.cs` | ✅ **PASSES** (see TEST_RESULTS) |
| GML: `obj_mp_net` (Create/Step/Async/Destroy/HUD) | `src/game/gml/net`, `…/diagnostics` | ✅ written; ⏳ unvalidated in-game |
| GML: `obj_mp_remote` (Create/Step/Draw) | `src/game/gml/players` | ✅ written; ⏳ unvalidated in-game |
| Staged UMT patch | `scripts/phase1_apply_mp.csx` | ⏸ staged; not applied |
| Chapter-1 backup + manifest | `backups/chapter1/` | ✅ created, verified |
| Steam P2P transport | — | ❌ not yet (next step) |

**Validated by real test:** the whole sync layer — handshake, 20 Hz state,
RTT, interpolation accuracy/smoothness, timeout disconnect, version rejection —
across four network profiles incl. a 10-minute simulated run (0 rejects).

## 4. Modularity (Step 7)
- `networking/` = Protocol + NetSession; `steam/` (future) + `transport/` =
  pluggable `ITransport`; `players/`+`rendering/` = GML remote entity;
  `synchronization/` = interpolation; `diagnostics/` = logs + HUD.
- Gameplay never touches the wire; only `NetSession` does. Swapping UDP→Steam
  touches **one** file. This is also the seam the future SDK will expose.

## 5. Known limitations / honest gaps
1. **No end-to-end game demo yet** — the patch is staged, not applied; the
   game↔sidecar link is unproven on the real runtime.
2. **The one real runtime unknown:** whether injected GML can call `network_*` and
   receive the Async Networking event in the patched Chapter-1 build. If not,
   fall back to the native-extension transport (C++ DLL) — tools for that are
   present (MSVC), but injection is riskier.
3. **Steam transport not coded yet** — only the plan + the clean seam exist.
4. **Launcher wiring** — DELTARUNE boots chapters via `DELTARUNE.exe`; exact way to
   launch the patched chapter (and reach the test room) is unverified.
5. **Single machine** — real internet/NAT behavior (Steam SDR) untested.
6. **No authority/anti-cheat** — PoC relays position only; trust model starts Phase 3.
7. **Memory/CPU with the game attached** — not profiled.
8. **Facing/animation mapping** is approximate (DELTARUNE's exact `facing`/walk
   variables need the decompile from Phase 0's to-do list to be precise).

## 6. Risks touched
- **R-3 (native extension)**: sidestepped for the PoC via the sidecar. ✔
- **R-1 (Steam AppID)**: deferred; dev uses 480. Still open for production.
- New: **game↔sidecar GML binding** is the PoC's critical-path unknown (see §5.2).

## 7. Recommended Phase 2 tasks (in order)
1. **Close the PoC:** apply the staged patch to a copy, validate `network_*` +
   Async event in-game, get two local instances seeing each other (loopback).
   *This is the real acceptance gate and should be step 1 of Phase 2.*
2. **Steam transport:** implement `SteamP2PTransport : ITransport` with
   Facepunch.Steamworks; lobby create/join; test on AppID 480.
3. **Two machines:** run across real internet; record latency/NAT/jitter.
4. **Decompile precision pass:** annotate `obj_mainchara` (exact `facing`, walk
   state, movement) and `scr_outside_camera` so state mapping and the future
   camera-target override are exact (carries Phase-0 to-dos forward).
5. **Independent camera override** for the case where the local player isn't
   `obj_mainchara`, plus a proper **test room** and a tiny **lobby/char-select**.
6. **3rd player** bring-up (registry already supports it).
7. **Reconnection** exercise end-to-end; **memory/CPU** profile with the game.
8. Resolve **R-1** (production Steam AppID path).

## 8. Bottom line
The networking and synchronization foundation is **built and proven in isolation**
with real metrics. The remaining work to a genuine two-client demo is well-scoped
and gated on: (a) your go-ahead to apply the staged patch, (b) coding the Steam
transport, and (c) a second machine. No success has been overclaimed.
