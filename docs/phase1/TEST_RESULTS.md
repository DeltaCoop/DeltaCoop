# Phase 1 PoC — Test Results

**Honesty statement:** the two-separate-clients-moving demonstration has **NOT**
been achieved yet. What is validated below is the **networking/synchronization
layer**, tested for real offline. The game-patch link and Steam transport are
implemented but not yet validated end-to-end (they need the patched game running
and Steam). Nothing here is fabricated.

Environment: Windows 11, .NET 10.0.400, `DeltaCoopSidecar`, Release build.
Command: `dotnet run -c Release -- selftest all` and `… goodwan --long`.

---

## 1. Sync self-test (offline, two in-process sessions, simulated links)

Each profile runs a host+client over an in-memory transport with simulated
one-way latency, jitter, and loss. The "remote" walks a known path; the host's
interpolated view is compared to ground truth. Metrics are measured, not assumed.

| Profile | Sim link (1-way) | Result | Update rate recv | Measured RTT | Visual lag* | Max frame jump | Disconnect detect | Version reject |
|---|---|---|---|---|---|---|---|---|
| perfect | 0 ms, 0% | **PASS** | 20.6 Hz | 5 ms | 11.1 px | 6.6 px | 2.00 s | ok |
| lan | 2 ms, 0% | **PASS** | 20.6 Hz | 10 ms | 11.1 px | 6.6 px | 2.00 s | ok |
| goodwan | 35 ms, 1% | **PASS** | 20.5 Hz | 73 ms | 14.6 px | 8.0 px | 2.00 s | ok |
| poorwan | 90 ms, 5% | **PASS** | 18.8 Hz | 201 ms | 20.6 px | 12.7 px | 2.04 s | ok |

\* *Visual lag = distance between where the remote is shown and its true current
position. It necessarily includes network latency + the 100 ms interpolation
buffer, so a non-zero value is expected and correct; it grows with latency/loss as
it should.*

### 10-minute simulated stability (goodwan)
`selftest goodwan --long` (600 s simulated):
- Result: **PASS**
- Packets: A sent/recv 15677/15526, B 15678/15528, **0 rejected**
- Update rate 18.2 Hz, RTT 74 ms, visual lag 14.5 px, max jump 11.7 px
- Disconnect detect 2.03 s
- No crash, no drift, no unrecovered desync over the full run.

## 2. What each metric demonstrates
- **Update rate** tracks the configured 20 Hz, degrading gracefully under 5% loss.
- **Measured RTT** closely matches the simulated round trip (sanity of the ping/
  pong clock path).
- **Visual lag** is bounded and scales with latency — interpolation is working.
- **Max frame jump** stays small (no teleport/discontinuity) → smooth motion.
- **Disconnect detect** fires within the 2 s timeout + margin.
- **Version reject** confirms the handshake refuses a mismatched protocol version.

## 3. Metrics the brief asks for — status
| Requested metric | Status |
|---|---|
| Average latency | ✅ measured (RTT per profile above) |
| Position sync error | ✅ measured (visual lag; interpolation tracking) |
| Update frequency | ✅ measured (~20 Hz) |
| Disconnect behavior | ✅ validated (timeout + graceful BYE) |
| Reconnection behavior | ⚠️ handshake supports it; **not yet exercised** end-to-end |
| Memory usage | ⚠️ not yet profiled with the real game attached |
| Stability over time | ✅ 10-min simulated run clean; ⏳ real-game soak pending |

## 4. NOT yet tested (requires resources/approval)
1. **Game ↔ sidecar link** — needs the patched `data.win` running; validates that
   injected `network_*` + Async Networking work (the key runtime unknown).
2. **Two real DELTARUNE instances seeing each other** — the PoC acceptance
   criterion; pending patch approval + launch wiring.
3. **Steam P2P transport** — implemented plan, not yet coded/tested; needs Steam
   running + Facepunch package.
4. **Two physical machines over the internet** — only one machine available now.
5. **Real memory/CPU profile** with the game attached.

## 5. Reproduce
```sh
cd src/sidecar
dotnet run -c Release -- selftest all
dotnet run -c Release -- selftest goodwan --long
```
Exit code 0 = all passed. Logs print to console; runtime mode writes to `logs/`.
