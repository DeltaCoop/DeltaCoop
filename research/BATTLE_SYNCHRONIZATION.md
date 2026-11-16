# BATTLE_SYNCHRONIZATION.md

The hardest subsystem: multiple players, each controlling their own SOUL, in one
shared battle, with shared enemy attacks and reaction-sensitive timing.

Grounded in verified objects: `obj_battlecontroller`, `obj_heart` (the SOUL),
`scr_moveheart`, `obj_bulletparent`/`obj_bulletgenparent`, `obj_monsterparent`,
plus bullet subclasses and `obj_battleblcon`/`scr_enemyblcon`.

---

## 1. The single-SOUL assumption
DELTARUNE's battle code assumes **one `obj_heart`**. Attack scripts move bullets
and test collision against *the* soul; `obj_bulletparent` collision events
reference the single heart; HP/damage is the single player's. **[ASSUMPTION — to
confirm by decompiling `obj_heart`, `obj_bulletparent` collision, and a sample
attack script.]** Every one of these is a shim target.

## 2. Model: one authoritative battle simulation (host)
- The **host runs the real battle**: `obj_battlecontroller` state machine, turn
  flow, enemy ACT/attack selection, bullet spawning, phase timers. **Enemy attack
  patterns are simulated once, on the host.** **[PROPOSAL]**
- Clients run a **visual mirror** of the battle: they spawn the same bullets on the
  same host timeline and render them, but **do not decide** damage.
- This satisfies "the original attack system should not be duplicated separately
  for every client" — there is one authoritative pattern source. **[PROPOSAL]**

## 3. Multiple SOULs
- N `obj_heart` instances (or a modified `obj_heart` with an `ownerPlayerId`), one
  per player: independent position, colour/mode, HP, invulnerability, damage.
  **[PROPOSAL]**
- **Ownership:** each client controls **its own** soul with **local prediction**
  (instant response to input — non-negotiable for reaction gameplay). Other
  players' souls are interpolated from `SOUL_STATE` relayed by the host.
- Soul colour/mode (red/blue/green mechanics, etc.) is per-player state.

## 4. Collision & damage — hybrid authority
The central tension: **responsiveness vs. fairness/consistency.**
- **Movement:** client-predicted, zero added input delay.
- **Collision/damage:** **host-validated.** Each tick the host has (a) its
  authoritative bullet positions and (b) each client's recently reported soul
  position (`SOUL_STATE`, timestamped). The host tests collision and issues
  `DAMAGE`. **[PROPOSAL]**
- **Lag-comp / anti-unfairness:** host evaluates collision against the soul
  position the client actually saw at that host tick (small rewind window), so a
  player isn't hit by a bullet that, on their screen, they dodged. Bound the window
  (e.g. ≤150 ms) to prevent abuse. **[PROPOSAL]**
- **Anti-cheat posture:** host sanity-checks reported soul positions (max speed,
  board bounds). We don't trust clients for damage. **[PROPOSAL]**

## 5. Shared timeline / timing
- Attacks are **scheduled on the host tick clock**. `BATTLE_SETUP` and
  `BATTLE_TICK` carry host tick stamps; clients schedule bullet spawns and phase
  changes relative to their estimated host clock (from `PING` offset).
- Prefer **"spawn event + deterministic trajectory"** over streaming every
  bullet's position: send *when/where/how* a bullet spawns and its motion rule;
  clients simulate its path locally in lockstep with the host's rule. Only
  non-deterministic/aimed bullets (e.g. homing on a specific soul) need periodic
  position corrections. This bounds bandwidth and keeps motion smooth. **[PROPOSAL]**

## 6. Turn / menu / ACT flow
- The FIGHT/ACT/ITEM/SPARE menu and turn structure assume one player choosing.
- Proposal: **each player gets their own turn input** (all players pick FIGHT/ACT/
  etc.), collected by the host, which resolves them into the battle in a defined
  order, then runs the shared enemy attack phase where **all souls dodge together**.
  Alternative simpler v1: host (or a designated "leader") drives menu; others only
  control their soul in the dodge phase. Decide in Phase 5. **[PROPOSAL]**
- FIGHT timing bars, ACT text, enemy `blcon` dialogue are mirrored to all.

## 7. HP, death, and battle end
- Per-player HP (`hp`/`maxhp` in player state). Host authoritative.
- Death handling: define co-op down/revive semantics (e.g. a downed player waits;
  game-over only if all down). This **changes original single-player game-over
  behaviour** and must be a deliberate design choice flagged for narrative
  preservation. **[PROPOSAL — design decision needed]**
- `obj_endbattle` / victory: host decides outcome, grants EXP/items once to the
  party, broadcasts.

## 8. Attack scripts that hardcode "the soul"
- Any attack referencing the single heart directly must be shimmed to operate on
  **all souls** (collision) while spawning **one shared pattern**. Catalogue these
  per encounter in `COMPATIBILITY_ANALYSIS.md`.
- SOUL transformations (shape/colour/gravity modes) and **battle-box transforms**
  (board resize/rotate) are global to the board but affect each soul's movement —
  apply board transforms authoritatively, let each soul react locally. **[PROPOSAL]**

## 9. Why this is feasible despite being hard
- Bullet patterns are **mostly deterministic scripts** → the "spawn+trajectory"
  approach keeps sync cheap and smooth.
- Souls are small, independent entities → per-player prediction is clean.
- The host already exists as the authority; battle is just another authoritative
  simulation it runs.
The risk is **volume and variety** of bespoke attacks (bosses especially), not any
single impossible mechanic.

## 10. Verification tasks (Phase 5)
1. Decompile `obj_heart` (movement/collision), `obj_bulletparent` collision event,
   `obj_battlecontroller` turn loop, and **one simple enemy attack** + **one boss
   attack** end-to-end. **[to-do, highest-value decompile]**
2. Classify bullets: deterministic vs. soul-aware/homing.
3. Prototype a **2-soul single-enemy** fight with one deterministic attack before
   touching bosses.

## 11. Risk
- **Highest in the project.** Mitigation: start with the simplest Chapter-1
  encounter, prove the hybrid-authority loop, then scale by compatibility matrix.
