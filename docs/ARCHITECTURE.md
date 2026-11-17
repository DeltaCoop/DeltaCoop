# DeltaCoop architecture

```
 machine A (host)                                        machine B (client)
┌───────────────────────────────┐                      ┌───────────────────────────────┐
│ DELTARUNE (launcher / chapter)│                      │ DELTARUNE (launcher / chapter)│
│  src/game/launcher  lobby UI  │                      │                               │
│  src/game/common    co-op     │                      │                               │
│    scr_mp_core   link, session│                      │                               │
│    scr_mp_chars  ownership    │                      │                               │
│    scr_mp_world  shared state │                      │                               │
│    scr_mp_coop   presence/HUD │                      │                               │
│    scr_mp_exit   exits, ready │                      │                               │
│    scr_mp_dialog text, votes  │                      │                               │
│    scr_mp_battle shared battle│                      │                               │
│    scr_mp_api    mod API      │                      │                               │
└──────────────┬────────────────┘                      └──────────────┬────────────────┘
   loopback UDP│ local protocol v2                                    │
┌──────────────┴────────────────┐   Steam P2P (or UDP)  ┌─────────────┴─────────────────┐
│ sidecar (C#, src/sidecar)     │◄─────────────────────►│ sidecar                       │
│  CoopRuntime   service loop   │   peer protocol v5    │                               │
│  CoopSession   handshake,     │                       │                               │
│                lobby, routing │                       │                               │
│  ReliableChannel, transports  │                       │                               │
└───────────────────────────────┘                       └───────────────────────────────┘
```

## Layers and their single responsibility

| Layer | Owns | Never does |
|---|---|---|
| **Transport** (`ITransport`: Steam P2P, UDP, in-memory) | moving datagrams to a peer key | reliability, meaning |
| **Session** (`CoopSession`, `ReliableChannel`, `LobbyModel`) | player ids, liveness, the lobby (host-authoritative), reliable/unreliable routing of *opaque* game messages, player-state relay + interpolation | interpreting game state |
| **Runtime** (`CoopRuntime`, `GameBridge`) | translating game commands ⇄ session calls; surviving the launcher→chapter switch | gameplay rules |
| **Game core** (`scr_mp_core`) | sidecar link, lobby view, session lifecycle, queries (`mp_active`, `mp_is_host`, `mp_owner_of`…) | world rules |
| **Ownership** (`scr_mp_chars`) | which player drives which character, on every screen | networking |
| **Shared world** (`scr_mp_world`) | the host-authoritative campaign state, snapshot, room follow, save guard, permissions | drawing |
| **Cooperative play** (`scr_mp_coop`, `scr_mp_exit`, `scr_mp_dialog`, `scr_mp_battle`) | who decides what, moment to moment: the input gate, presence/AFK/HUD, exits, ready checks, dialogue authority, votes, battle control — see `docs/COOP_GAMEPLAY.md` | changing what the game does with a press |
| **API** (`scr_mp_api`) | the public surface for other mods | — |

Separation that matters: **networking knows nothing about DELTARUNE; gameplay sync knows nothing about Steam.**
All gameplay messages are opaque bytes to the sidecar, so the same game layer would run over any transport —
or with no network at all (local co-op) once local input devices are added as owners.

## Character ownership (the unifying idea)

One table: character (Kris, Susie, Ralsei, Noelle) → owning player (lobby member) or nobody.
On each machine a character is driven by exactly one of:

| Owner | Driver on this machine |
|---|---|
| the local player | this machine's `obj_mainchara`, wearing the character's walking sprites (real input, collision, interaction, camera) |
| another player | an `obj_mp_remote` puppet fed by that player's state |
| nobody | the game's own follower AI (`obj_caterpillarchara`), untouched |

The vanilla follower of an owned character is hidden so nobody exists twice. Local co-op fits the same
table as a fourth driver ("a local input device") — the hook point exists (`mp_after_input`), the driver
does not yet.

## Host authority

- **Lobby**: only the host mutates `LobbyModel`; clients send requests (pick, ready) and render the
  broadcast copy. Uniqueness of characters, the empty slot, ready and start gating are host rules.
- **World**: every game diffs its tracked globals against a shadow. A client's change is a *request*;
  the host validates (e.g. story progress never decreases; mod filters), applies and broadcasts. Host order
  is the truth, so simultaneous conflicting changes converge.
- **Snapshot**: a joining/late client asks the host until it receives the full tracked state, then enters
  the host's room. This is the host's save travelling in memory.
- **Rooms**: exits are cooperative — proposed, gathered at, confirmed, then the host's GO runs the door
  in every game. Room changes that are not doors (story) are announced and followed, ordered by the host.
- **Dialogue / battles**: one player decides at a time (the Kris player for text, each character's owner
  for that character's commands, timing and soul); the original code runs in every game, fed with the
  deciding player's presses. Details: `docs/COOP_GAMEPLAY.md`.
- **Responsiveness**: a player's own movement is never delayed — it is simulated locally and streamed
  (20 Hz, unreliable, interpolated 100 ms behind on receivers).

## Session lifecycle

```
chapter select ──"Multiplayer"──► lobby (create / join) ──► pick chapter+save (host), characters, ready
      ▲                                                             │ host: START
      │ return to chapter select (host un-starts the lobby)         ▼
      └──────────────── chapter runs ◄── every launcher starts the chapter through the original transition
                         host: scr_load(chosen file)      clients: wait → snapshot → follow host's room
```

## Safety properties

- Guests never write save files while a session is active (`scr_saveprocess` is gated).
- The installer backs up every original file outside the Steam folder with a SHA-256 manifest and
  restores byte-identical files on uninstall.
- With no session active every hook is inert: single-player behaves as the original.
- Development/test builds use a renamed save area (`DELTARUNE_coopA/B`), so tests cannot touch real saves.

## Known limitations (precise)

The full list for the cooperative systems is in `docs/COOP_GAMEPLAY.md` §6. In short:
1. Not yet tested between two real machines over Steam with v0.7 (everything ran on one PC, loopback UDP).
2. Battles are tested in Chapter 1 only; Chapters 2–5 compile and pass the smoke test, their battles and
   special SOUL modes were not played cooperatively.
3. Cutscene *movement* is not mirrored (text is). Aimed bullets aim at your own soul on your screen.
4. Local co-op (several players on one PC) is designed into the ownership table but not implemented.
5. No host migration. If the host leaves, clients keep retrying; the shared world lives in the host's game.
6. The Multiplayer entry is on the chapter-select list; if the launcher first shows "Continue from
   Chapter N?", choose "No"/"Chapter Select" to reach it.
7. Steam uses AppID 480 (Spacewar) for lobbies; see `docs/phase1/STEAM_INVITES.md` for what that limits.
