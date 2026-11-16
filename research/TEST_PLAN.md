# TEST_PLAN.md

How each subsystem is validated. Guiding rules (from the brief):
- **Do not fabricate successful tests.** A feature is "done" only with logged
  evidence.
- Every compatibility/behaviour claim links to a recorded test in `tests/`.

---

## 1. Test environments
- **T0 — single machine, two instances, loopback transport.** Run two game
  instances locally against a loopback/sidecar transport (no Steam) to test
  gameplay sync logic deterministically and cheaply. **[primary dev loop]**
- **T1 — single machine, two instances, real Steam (AppID 480).** Validates the
  Steam lobby + P2P path locally.
- **T2 — two physical machines over the internet.** The real target; validates
  latency, NAT traversal (SDR), jitter, packet loss. Required for PoC sign-off.
- **T3 — three machines.** 3-player stability.
- Network conditioning: use a WAN emulator (clumsy/netem) to inject latency/loss
  for prediction/interpolation tuning.

## 2. Test types
- **Unit** — serialization round-trips, protocol encode/decode, save-schema
  read/write (`src/networking`, `src/saves`).
- **Integration** — two-instance scenarios driven by scripted inputs (T0).
- **Soak** — long sessions to catch drift/leaks/desync.
- **Manual playthrough** — recorded co-op runs per room/encounter.
- **Regression** — re-run after each DELTARUNE build update (R-9) and each protocol
  version bump.

## 3. Per-subsystem test matrix

### Networking core
- Protocol version mismatch → handshake rejected. 
- Reliable ordered delivery of `WORLD_EVENT`; unreliable `PLAYER_STATE` loss
  tolerated (drop 10% → motion still smooth).
- Malformed/out-of-range message → rejected, session stable.

### Steam layer
- Create lobby; second client discovers + joins via invite and via friends.
- Member metadata (character pick) round-trips.
- P2P connect over internet (T2); reconnect after transient drop.

### Players + remote rendering
- Remote avatar position error < threshold vs. ground truth at 100 ms RTT.
- Animation state matches (walk/idle/run) within 1–2 frames.
- Correct depth sorting vs. world objects.

### Cameras
- Each instance's camera tracks **its own** player; remotes visible in-frame.
- Cutscene camera mirror matches host for participants.

### World sync
- Flag set by host propagates to all; client cannot set a story flag locally
  (attempt is ignored).
- Two players interacting same object → exactly one authoritative result.
- Dialogue owner advances; spectators mirror text/portrait; no double-advance.
- Door transition moves the party together (v1); no one left behind/soft-locked.

### Save system
- `scr_save`/`scr_load` round-trip of our schema is byte-faithful on a copy.
- Backup created before first write to an existing slot.
- Co-op writes target dedicated slot; personal single-player slots untouched
  (checksum before/after).
- Simulated crash mid-save → slot not corrupted (atomic rename verified).
- Reconnecting client adopts host snapshot; discards stale mirror.

### Battle sync (staged)
1. 1 soul, 1 enemy, 1 deterministic attack (sanity).
2. 2 souls, 1 enemy, deterministic attack: both souls independent; host-validated
   collision; no unfair hits at 100 ms RTT (lag-comp check).
3. 2 souls + soul-aware/homing bullet: targeting rule correct & synced.
4. 2 souls + board transform: board applies to all; souls clamp locally.
5. 3 souls; then boss multi-phase; then stress (Jevil) for bandwidth/perf.
- Record: hit fairness, desync incidents, bandwidth, frame timing.

### Resilience
- Client drop mid-overworld and mid-battle → host continues; rejoin resyncs.
- Host drop → graceful end; host's last save intact (verified by reload).

## 4. Proof-of-Concept sign-off (Phase 1 gate)
**PASS criteria (all required, on T2 — two machines, real internet):**
1. Both players create/join a Steam lobby and establish a P2P connection.
2. Both enter the shared test room.
3. Each controls their **own** character with local-feel responsiveness.
4. Each **sees the other** moving, smoothly interpolated, for ≥10 minutes with no
   crash and no unrecovered desync.
5. A transient disconnect recovers (reconnect resyncs position).
Evidence: recording + logs committed to `tests/poc/`.

## 5. Evidence & reporting
- Each test run logs: build id, protocol version, participants, scenario, result,
  metrics, artifacts (recording/log path).
- Compatibility matrix rows flip from UNTESTED only when a linked `tests/` record
  exists. No exceptions.

## 6. Tooling
- `tools/winparse.py` for data inventory/regression after updates.
- A scripted-input harness (T0) to replay deterministic scenarios.
- WAN emulator for latency/loss profiles.
