# SAVE_SYSTEM.md

Shared campaign save: how DELTARUNE stores data, and the safe host-authoritative
sync strategy. Grounded in verified facts.

---

## 1. How DELTARUNE saves (verified)
**[VERIFIED]:**
- Save scripts: `scr_save`, `scr_load`, `scr_saveprocess`, `scr_saveprocess_ut`,
  `scr_tempsave`, `scr_tempload`, `ossafe_savedata_save/load`,
  `scr_chapter_save_file_exists`, text I/O wrappers `ossafe_file_text_open_*`,
  `..._writeln`, `..._readln`, `..._read_real/string`.
- On-disk location: `%LOCALAPPDATA%\DELTARUNE\`
  - `filechN_slot` — per-chapter save (N=1..5; slots 0..9). Ch1 ≈ 41 KB,
    Ch2–5 ≈ 12 KB. Slot `_9` appears auto/quick. **[HYPOTHESIS for _9]**
  - `dr.ini` — global cross-chapter flags.
  - `config_N.ini`, `keyconfig_N.ini`, `true_config.ini`, `steam_autocloud.vdf`.
- **Format: plain, newline-delimited, positional value list.** Reading a slot
  shows: line 1–2 = chosen character names, then a long sequence of integer flags.
  `scr_load` reads line-by-line into globals/`global.flag[]` in a fixed order;
  `scr_save` writes them back in the same order. **[VERIFIED structure; exact field
  order requires decompiling `scr_save`/`scr_load`.]**

**Consequence:** the save is a **flat ordered schema**. Once `scr_save`/`scr_load`
are decompiled, we have an exact field map — making snapshotting, diffing, and
merging straightforward (it's just an ordered array of numbers + a couple of
strings). This is a **favorable** format for sync. **[ASSUMPTION]**

## 2. Requirement
One shared campaign; **host authoritative**. Clients never independently advance
the main story or write the campaign save. Handle new game, existing-save
selection, saving, disconnects, reconnection, recovery. Never overwrite original
saves without backups.

## 3. Strategy: host owns the campaign save
1. **Host selects the save** (existing slot or new game) in the lobby.
2. On session start, the host loads the chosen slot into memory (its
   authoritative `global.*` state) and **broadcasts an initial `SAVE_SYNC`
   snapshot** so clients boot into the same world state. **[PROPOSAL]**
3. During play, **only the host's `global.flag[]` is canonical**; world events are
   host-driven (see `WORLD_SYNCHRONIZATION.md`). Clients' local globals are kept in
   sync via `WORLD_EVENT`/`SAVE_SYNC` deltas but are never persisted as a campaign.
4. **Saving:** at a save point, only the **host** runs `scr_save` to the campaign
   slot. A client reaching a save point sends a *request*; the host performs the
   save and broadcasts confirmation. **[PROPOSAL]**

## 4. Safety: never clobber original saves
- **Backups:** before the first session that targets an existing slot, copy
  `%LOCALAPPDATA%\DELTARUNE\filechN_*` + `dr.ini` into `backups/` (gitignored) with
  timestamp + checksum manifest. **[PROPOSAL — mandatory before Phase 4.]**
- **Separate co-op slots:** strongly prefer writing co-op progress to **dedicated
  slots** (e.g. a reserved slot index or a `DELTARUNE_coop\` subfolder) rather than
  the player's personal single-player slots, so solo saves are untouched by
  default. **[PROPOSAL]**
- Single-player mode must remain available with original behaviour → our hooks
  must be **inert unless a co-op session is active**. **[PROPOSAL]**

## 5. Client-side save handling
- Clients keep the shared state **in memory** for the session. They may write a
  **local mirror/cache** (for crash recovery / reconnect speed) clearly separated
  from their own single-player saves, but it is **not** the campaign of record.
  **[PROPOSAL]**
- On reconnect, the host re-sends a full `SAVE_SYNC` snapshot; the client discards
  its stale mirror and adopts host state.

## 6. Disconnect / reconnect / recovery
| Event | Behaviour |
|---|---|
| Client disconnect | Host continues; player's avatar frozen/removed; host save unaffected |
| Client reconnect | Host sends full snapshot (state + room/battle context) |
| Host disconnect | **The authoritative save lives on the host.** v1: session ends gracefully; host's last save is the record. Clients return to menu. |
| Crash during save | Host writes to a **temp file then atomically renames** over the slot (never partial-write the real slot); keep previous slot as rolling backup. **[PROPOSAL]** |

## 7. Host migration (stretch goal) — honest assessment
Full host migration needs: (a) a client already holding a recent `SAVE_SYNC`
snapshot, (b) transfer of save-authority + ownership, (c) re-forming the star
topology around the new host, (d) agreement on the last committed save point.
- **(a)** is cheap — we can push periodic full snapshots to all clients so any can
  become host. **[PROPOSAL]**
- **(b)–(c)** require the networking layer to re-designate authority and re-point
  connections (new listen socket, reconnect others). Non-trivial but bounded.
- **(d)** risk: progress since the last host save point may be lost; mitigate by
  frequent autosnapshots. **[PROPOSAL]**
- **Verdict:** feasible as a later milestone; **do not** assume it for v1. v1 =
  graceful end + preserved host save. **[PROPOSAL]**

## 8. Cross-chapter / dr.ini
- `dr.ini` global flags (chapter completion, cross-chapter unlocks) should be
  updated on the host only, and mirrored to clients for display. Co-op completion
  should write to **co-op-scoped** global state where possible to avoid polluting a
  player's personal cross-chapter record. **[PROPOSAL, HYPOTHESIS re: exact
  dr.ini keys]**

## 9. Verification tasks
1. Decompile `scr_save` + `scr_load` → produce the exact ordered field schema
   (the single most valuable save artifact). **[to-do]**
2. Decompile `scr_saveprocess`/`scr_tempsave` → understand in-memory snapshotting
   (reusable for `SAVE_SYNC`). **[to-do]**
3. Map which globals are per-chapter vs. in `dr.ini`.
4. Confirm slot `_9` semantics.

## 10. Risk
- **Low–medium.** Format is simple and tractable; main risks are (i) exact field
  order correctness (mitigated by decompiling `scr_load`) and (ii) accidental
  clobbering of personal saves (mitigated by dedicated co-op slots + backups).
