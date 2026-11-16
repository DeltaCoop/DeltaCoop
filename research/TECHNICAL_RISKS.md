# TECHNICAL_RISKS.md

Ranked risks with likelihood, impact, and mitigation. Likelihood/Impact: L/M/H.

---

## R-1 — Steam AppID / licensing context for the networking layer  ·  L:M I:H
We don't own DELTARUNE's AppID (1671210), yet we need a Steam context for
lobbies/relay. Dev can use AppID 480 (Spacewar), but the **production** story is
unclear (own AppID? community relay? direct IP fallback?).
- **Mitigation:** prototype on 480 in Phase 1; spike a production path (register a
  free Steamworks AppID for the mod's networking vs. non-Steam transport fallback
  like a direct/relayed UDP). Decide before Phase 2. Keep transport behind the
  `src/networking` interface so it can change without touching gameplay.

## R-2 — Battle synchronization complexity  ·  L:H I:H
Many bespoke attacks hardcode the single soul; bosses add phases, board
transforms, SOUL transformations. Volume, not any single blocker.
- **Mitigation:** hybrid authority (predicted movement, host-validated collision);
  spawn-event+trajectory model; start with the simplest Ch1 fight; scale via the
  compatibility matrix with real tests.

## R-3 — Injecting a native Steam extension into a patched `data.win`  ·  L:M I:H
Adding an `EXTN` entry + shipping DLLs via UndertaleModTool may be fiddly; the
extension ABI only passes doubles/strings + async events.
- **Mitigation:** Chapter 5 already loads native DLLs (proof it works). Fallback =
  **localhost sidecar** using GM's built-in `network_*` sockets (R-3 downgrades to
  M impact). Validate both in Phase 1.

## R-4 — One-protagonist scripted content (cutscenes/puzzles)  ·  L:H I:M
DELTARUNE is dense with scripts that assume a single controllable Kris. Each needs
arbitration (owner/spectator, input locks) to avoid breaking narrative or
soft-locking.
- **Mitigation:** host-authoritative cutscene mirror + input-lock non-participants;
  per-scene handling catalogued; preserve original flow by default.

## R-5 — "Different rooms simultaneously" is not native  ·  L:H I:M
A GM instance has one active room; co-visibility across rooms isn't supported
natively.
- **Mitigation:** v1 = party-linked same-room co-op; v1.5 = room-scoped visibility
  (see others only when in your room). Set expectations early; don't promise full
  cross-room co-visibility.

## R-6 — Save corruption / clobbering personal saves  ·  L:M I:H
Writing campaign progress could overwrite a player's single-player saves or
partial-write on crash.
- **Mitigation:** mandatory backups before Phase 4; dedicated co-op slots/folder;
  atomic temp-file-then-rename writes; host-only save authority.

## R-7 — Host disconnect / migration  ·  L:M I:M
Authoritative state + save live on the host; losing the host risks lost progress.
- **Mitigation:** v1 = graceful end with host's last save preserved; push periodic
  full snapshots to all clients so migration becomes possible later; migration is a
  stretch goal, not a v1 promise.

## R-8 — Determinism / desync drift  ·  L:M I:M
Floating point, RNG, and instance ordering differ across machines; mirrored
simulations can drift.
- **Mitigation:** host-authoritative for anything that matters; clients are
  appliers/visual mirrors; periodic authoritative snapshots to correct drift; avoid
  lockstep determinism assumptions.

## R-9 — Game updates break our patches  ·  L:M I:M
A DELTARUNE Steam update changes `data.win`, invalidating our bytecode patches and
decompiled offsets.
- **Mitigation:** express patches as **scripted transforms** (UMT `.csx`) against
  named objects/scripts, not raw byte offsets, so they re-apply after updates; pin
  the tested build (24484059) and re-validate on update; keep a build-compatibility
  note.

## R-10 — No UMT CLI → non-reproducible builds  ·  L:L I:M
Only the GUI ships; manual patching isn't reproducible.
- **Mitigation:** obtain the matching UMT CLI for scripted builds; meanwhile keep
  all patches as committed `.csx` scripts in `scripts/` so the process is
  documented even if run via the GUI.

## R-11 — C/C++ toolchain unverified  ·  L:L I:M
Building the Steam extension DLL needs MSVC/Build Tools, not yet confirmed present.
- **Mitigation:** verify in Phase 1; install Build Tools (with approval) or use the
  sidecar fallback (can be C#/.NET, which is present via the bundled runtime, or
  Rust/Go).

## R-12 — Scope / longevity  ·  L:H I:M
This is a very large, multi-subsystem project; risk of stalling.
- **Mitigation:** strict phase gates; PoC-first; each phase delivers something
  demonstrable; compatibility matrix makes battle scope incremental.

---

## Risk heat summary
| ID | Risk | L | I |
|---|---|---|---|
| R-2 | Battle sync complexity | H | H |
| R-1 | Steam AppID/licensing | M | H |
| R-3 | Native extension injection | M | H |
| R-6 | Save corruption/clobber | M | H |
| R-4 | One-protagonist scripts | H | M |
| R-5 | Different-rooms not native | H | M |
| R-12 | Scope/longevity | H | M |
| R-7 | Host migration | M | M |
| R-8 | Desync drift | M | M |
| R-9 | Game updates break patches | M | M |
| R-10 | No UMT CLI | L | M |
| R-11 | C/C++ toolchain | L | M |

**Top 3 to burn down first in Phase 1:** R-1, R-3 (both answered by the PoC), then
plan R-2 before Phase 5.
