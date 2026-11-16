# COMPATIBILITY_ANALYSIS.md

Per-encounter compatibility matrix for co-op. Target chapters 1–5; architecture
extensible to future chapters.

> **Rule:** no encounter is marked "compatible" without actual testing. This
> document currently records **inventory + predicted difficulty**, not verified
> compatibility. Status starts at **UNTESTED** for everything.

Legend — Difficulty: 🟢 low / 🟡 medium / 🔴 high.
Status: **UNTESTED** (default), later → PARTIAL / CO-OP-OK / BLOCKED.

---

## 1. Why a matrix is necessary
Battle attack scripts hardcode "the soul", and bosses add multi-phase logic, SOUL
transformations, battle-box transforms, and scripted sequences. Each must be
individually shimmed (see `BATTLE_SYNCHRONIZATION.md`) and then **tested** with
2–3 souls. Compatibility is empirical.

## 2. Classification axes (per encounter)
1. **Soul model** — standard red soul vs. transformed (colour/gravity/shape).
2. **Bullet determinism** — deterministic pattern vs. soul-aware/homing/aimed.
3. **Board transforms** — does the battle box resize/rotate/move?
4. **Scripted singletons** — does the fight script "the protagonist" directly
   (dialogue-locked actions, cutscene attacks)?
5. **Turn/menu specials** — non-standard menu, timed inputs, multi-target.
6. **Game-over semantics** — custom death/continue behaviour.

A fight is harder to co-op the more of axes 1/3/4/6 it uses.

## 3. Chapter 1 — verified object inventory
**Standard enemies [VERIFIED objects]:** `obj_dummyenemy`, `obj_ralseienemy`,
`obj_clubsenemy` (+`_old`), `obj_diamondenemy`, `obj_heartenemy`,
`obj_checkers_enemy`, `obj_smallcheckers_enemy`, `obj_jigsawryenemy`,
`obj_ponman_enemy`, `obj_rabbick_enemy`, `obj_bloxer_enemy`, `obj_susieenemy`,
`obj_placeholderenemy`, overworld: `obj_chaseenemy`, `obj_testoverworldenemy`.

**Bosses [VERIFIED objects]:** `obj_lancerboss` / `obj_lancerboss2` /
`obj_lancerboss3` (+`obj_lancerbattle2_event`), `obj_king_boss` / `obj_king_body`
(+`obj_chainking`, `obj_kingcutscene`), and `obj_jokerbattleevent` (the secret
boss **Jevil** encounter event). **[ASSUMPTION re: which is Jevil — confirm.]**

### Chapter 1 predicted matrix
| Encounter | Type | Pred. difficulty | Notes | Status |
|---|---|---|---|---|
| Dummy / tutorial (`obj_dummyenemy`, `obj_tutorialbattleevent`) | standard | 🟢 | Best first PoC target — minimal attacks | UNTESTED |
| Early card enemies (clubs/diamond/checkers/hearts) | standard | 🟢–🟡 | Mostly deterministic bullets | UNTESTED |
| Jigsawry / Ponman / Rabbick / Bloxer | standard | 🟡 | Some soul-aware bullets | UNTESTED |
| Lancer fights (`obj_lancerboss`/2/3) | boss, multi-phase | 🟡–🔴 | Phases, scripted dialogue beats | UNTESTED |
| King (`obj_king_boss`) | boss, multi-phase | 🔴 | Big patterns, board effects, scripted finale | UNTESTED |
| Jevil (`obj_jokerbattleevent`) | secret boss | 🔴 | Dense bullet hell, chaos patterns — stress test | UNTESTED |

## 4. Chapters 2–5
- Chapter 2: 1328 objects, 278 rooms (verified counts) — much larger; includes
  Queen, secret boss, and more complex board mechanics. **[HYPOTHESIS re: specific
  bosses — enumerate from `dump_ch2.txt` in a dedicated pass.]**
- Chapters 3–5: largest data files (126–165 MB); inventory pass pending. Known to
  include set-piece bosses with heavy scripting. **[HYPOTHESIS]**
- Action: run `tools/winparse.py` enemy/boss enumeration per chapter and extend
  this matrix before each chapter's phase.

## 5. Known high-risk mechanics to watch (any chapter)
- **SOUL transformations** (blue/gravity, shape changes): must apply per-soul;
  shared vs. per-player transform is a design call per fight.
- **Battle-box transforms** (resize/rotate/split boxes): apply board transform
  authoritatively; each soul clamps to the transformed board locally.
- **Scripted attacks with dialogue locks**: route through the host cutscene/event
  mirror; decide which player "answers".
- **Aimed/homing bullets**: need a target soul; define targeting rule (random soul,
  nearest, round-robin) and sync it.
- **Game-over / continue**: co-op down/revive changes original semantics — flag as
  a deliberate narrative deviation.

## 6. Method to fill this matrix (per encounter)
1. Decompile the enemy/boss object + its attack scripts.
2. Classify on the 6 axes (§2).
3. Implement shims (multi-soul collision, board transform handling).
4. Test with 2 then 3 souls on real network; record Status + issues.
5. Only then mark CO-OP-OK.

## 7. Non-goals
- Existing single-player mods' encounters are out of scope.
- "Compatibility" claims require logged test evidence in `tests/`.
