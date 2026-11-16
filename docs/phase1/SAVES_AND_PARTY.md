# Saves, party & controlling Susie/Ralsei — research (Step C)

Research only — **no implementation**. All "verified" facts below come from decompiling
Chapter 1 `data.win` with `tools/patcher decompile` (read-only; the game was not run and
no save was touched). Scripts cited: `scr_saveprocess`, `scr_load`, `scr_setparty`,
`scr_makecaterpillar`, plus `obj_caterpillarchara` / `obj_heroparent`.

---

## 1. How saves are stored (verified)

- **Location:** per-chapter files `filech1_<slot>` in the GameMaker save sandbox —
  on Windows `%LOCALAPPDATA%\DELTARUNE\`. Written via `ossafe_file_text_*` (= plain
  `file_text_*` on PC). A global `dr.ini` + Steam autocloud also exist.
- **Format:** a **line-based text file**, one value per line, written in a fixed order
  by `scr_saveprocess(slot)` and read back in the same order by `scr_load()`. There is
  no header/length framing — position in the file IS the schema.
- **Slot selection:** `global.filechoice` picks the slot; `file = "filech1_" + string(global.filechoice)`.
  **Slot 9 is the "temp" slot** — `scr_tempsave`/`scr_tempload` just set
  `global.filechoice = 9` and call the normal save/load (so "temp" still writes to disk,
  it is not an in-memory save).
- **Field order (verified, abridged):** `truename`; `othername[0..5]`;
  **`char[0]`, `char[1]`, `char[2]`** (the party roster); `gold`, `xp`, `lv`, `inv`,
  `invc`, `darkzone`; then per party slot (4): `hp/maxhp/at/df/mag/guts/charweapon/
  chararmor1/chararmor2/weaponstyle`; light-world stats (`l*`); `litem[0..7]`,
  `phone[0..7]`; **`flag[0..9998]`** (9999 story flags); `plot`; **`currentroom`**; `time`.
- `scr_load()` ends with `room_goto(__loadedroom)` (from `global.currentroom`).

**Takeaway:** the entire campaign state lives in GameMaker **globals**; the save file is
just a serialization of them. That is the lever for everything below.

---

## 2. Party composition — which chars are available when (verified)

- The party roster is **`global.char[0..2]`** (character ids per slot; slot 0 = leader).
- `scr_setparty(addSusie, addRalsei)` builds the follower chain: `scr_getchar(2)` →
  **Susie**, `scr_getchar(3)` → **Ralsei**, each turned into a follower via
  `scr_makecaterpillar(...)`. So the character ids used in Ch.1 are **Kris (leader),
  Susie = 2, Ralsei = 3**.
- **Availability is plot-driven:** who is in `global.char` / spawned by `scr_setparty`
  depends on story progress (the `global.flag[...]` / `global.plot` values in the save).
  Early Ch.1 = Kris alone; Susie joins; later Ralsei joins. So "what party is available"
  is a function of the loaded save's flags, not a fixed set.

---

## 3. Controlling Susie or Ralsei — what's needed (verified + gap analysis)

Verified mechanics:
- Only **`obj_mainchara` (Kris)** reads movement input and is the camera target
  (confirmed earlier: its Create/Step drive movement; `scr_depth` sorts it).
- **Susie/Ralsei in the overworld are followers**, `obj_caterpillarchara` instances
  (parent `obj_heroparent`) created by `scr_makecaterpillar`. They do **not** read input;
  they replay Kris's recorded breadcrumb path at an offset (`target = 12 + slot*12`,
  interpolated by `scr_caterpillar_interpolate`). They have their own directional sprites
  (e.g. Ralsei us/d/r/l = 208/206/211/209).

Therefore, to let player 2 **control** Susie/Ralsei, the follower must stop auto-following
and be driven by that player instead. Needed pieces:
1. **Detach** the chosen `obj_caterpillarchara` from the breadcrumb follow (skip
   `scr_caterpillar_interpolate` for it, or spawn a dedicated controllable object that
   reuses the same sprites/collision as `obj_mainchara`).
2. **Bind input/authority**: locally, player 2's inputs move their own character; over the
   network, that character is the *remote* avatar on player 1's screen (already handled by
   `obj_mp_remote`). So each client controls its own leader-like entity and renders the
   other as a remote.
3. **Identity/sprite**: pick the character id (2/3) so the right sprites + name are used.
4. **Collision/interaction scope** (later): decide whether the 2nd character can trigger
   interactions, battles, cutscenes, or is movement-only first (recommended for the PoC).

This is a Phase-2 feature, not done here.

---

## 4. Passing the host's chosen slot to the guest **in memory** (proposed architecture)

Goal: the host picks a save slot; the guest plays that campaign **without writing to the
guest's disk** (keep the guest's own saves/cloud untouched — project rule).

Because the save is just serialized globals (§1), the clean design is a **memory-only
state transfer** that reuses the known field order and never calls `file_text_*` on the
guest:

1. **Host → serialize.** Read the host's chosen `filech1_<slot>` (or the host's live
   globals) and pack the exact `scr_saveprocess` field set into a binary buffer. (The
   9999 `flag[]` entries dominate size; most are 0, so RLE/zlib shrinks it to a few KB.)
2. **Transmit** the buffer host → guest over the sidecar (a new reliable "campaign state"
   message; one-shot at session start, so reliability > the unreliable state channel).
3. **Guest → apply in memory.** A custom "load from buffer" routine mirrors `scr_load`'s
   field order but assigns straight into `global.*` (char, flag, gold, currentroom, …)
   with **no `file_text_*` call**, then `room_goto(global.currentroom)`. The guest's disk
   and Steam cloud are never written.
4. **Guard the guest's saves:** disable/redirect any save path on the guest during co-op
   (e.g. make `obj_savepoint`/`scr_save` a no-op or route to a throwaware in-memory slot),
   so an accidental in-game save can't clobber the guest's real files.

Why not reuse slot 9 (temp)? Because `scr_tempsave`/`tempload` still hit the disk (§1);
the requirement is explicitly *no guest disk write*, so the apply step must bypass files.

Open questions for Phase 2 (not yet verified):
- Exact `scr_load` handling when `global.filechoice == 9` (there is special-casing at
  `scr_load:328`) — confirm it is safe to imitate for the in-memory path.
- Which globals beyond the saved set must be re-derived after an in-memory load (e.g.
  `scr_setparty` to respawn followers, inventory/flag-driven room objects).
- Determinism: both clients must agree on room/flags so scripted events line up.

---

## 5. Verified by running vs not
- **Verified (read-only decompile):** save file name/location/format and field order;
  `global.char[0..2]` is the roster; Susie=2/Ralsei=3 via `scr_setparty`/`scr_makecaterpillar`;
  followers are non-input `obj_caterpillarchara` that replay Kris's path.
- **NOT verified (proposal only):** the in-memory transfer and the 2nd-character control
  model are designs, not implemented or run. No save was read, written, or transferred.
