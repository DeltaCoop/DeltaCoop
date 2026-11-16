# STEAM_NETWORKING_ANALYSIS.md

How Steam provides lobbies and transport, and how to bridge Steamworks into a
GameMaker (VM) game. Labels: **[VERIFIED]**, **[ASSUMPTION]**, **[HYPOTHESIS]**,
**[PROPOSAL]**.

> **Separation of concerns (brief's warning, confirmed correct):** a Steam
> *lobby* is matchmaking/presence only. It does **not** synchronize gameplay.
> Gameplay runs over a **separate networking transport**. We use the lobby to find
> peers and exchange connection info, then open a transport connection for the
> actual game traffic.

---

## 1. The two Steam subsystems we need

### A. Steam Matchmaking / Lobbies — `ISteamMatchmaking`
Gives us the L4D-style lobby:
- `CreateLobby(type, maxMembers)` → host creates a lobby (2–3 slots).
- `RequestLobbyList` / friends list / `InviteUserToLobby` → discovery & invites.
- Lobby **metadata** (`SetLobbyData`/`GetLobbyData`) — key/value store for state
  like chosen save, chapter, character picks, "ready" flags, protocol version.
- Member metadata (`SetLobbyMemberData`) — per-player character choice.
- Callbacks: `LobbyCreated_t`, `LobbyEnter_t`, `LobbyChatUpdate_t` (joins/leaves),
  `LobbyDataUpdate_t`, `GameLobbyJoinRequested_t` (friend "Join Game" / invite
  accept). **[VERIFIED — standard Steamworks API]**
- The **lobby owner** (`GetLobbyOwner`) is a natural **host** designation.

### B. Steam Networking (transport) — pick one
Steam offers several generations of networking API:

| API | Status | Notes |
|---|---|---|
| `ISteamNetworking` (legacy P2P: `SendP2PPacket`) | **Deprecated** | Simple, but legacy. Avoid for new work. |
| **`ISteamNetworkingSockets`** | **Current, recommended** | Connection-oriented sockets, reliable+unreliable lanes, message coalescing, encryption, NAT traversal via Steam relays (SDR). **[PROPOSAL — primary transport]** |
| `ISteamNetworkingMessages` | Current | Connectionless, UDP-like send-to-SteamID. Easier API, good for small peer meshes. Viable alternative/complement. |

**[PROPOSAL]** Use **`ISteamNetworkingSockets`** as the primary transport:
- Host calls `CreateListenSocketP2P`; clients `ConnectP2P` to the host's SteamID
  (virtual port). This yields a **star topology** (all clients ↔ host), which
  matches our **host-authoritative** model perfectly.
- Reliable lane for control/events/state-sync; unreliable lane for high-rate
  position updates (we re-send latest state anyway).
- Steam Datagram Relay (SDR) handles NAT/firewall traversal and hides player IPs.
- `ISteamNetworkingMessages` is the fallback if socket lifecycle proves fiddly
  from the extension boundary. **[HYPOTHESIS]**

### C. Which App ID?
- During development we can use Steam's **test/sample AppID 480 (Spacewar)** to
  exercise lobbies + networking without owning a Steamworks app. **[VERIFIED —
  common practice]**
- Shipping a mod under DELTARUNE's own AppID (1671210) is **not** something we
  control (that's Toby Fox's app). **[VERIFIED]** This has real consequences:
  - **[HYPOTHESIS]** We likely initialize Steam against **480** (or a dedicated
    AppID we register) rather than 1671210, because we cannot provision our own
    lobby metadata/relay config under someone else's app. To be validated in
    Phase 1.
  - Players still **launch their own owned copy** of DELTARUNE (ownership/licensing
    unaffected); the mod's Steam layer runs its own `SteamAPI_Init` context.
  - This is **the single biggest open question** in the Steam layer — flagged in
    `TECHNICAL_RISKS.md` R-1.

---

## 2. Bridging Steamworks (C++) into GameMaker (VM)

GameMaker GML cannot call the Steamworks C++ SDK directly. Options:

### Option 1 — **Native GameMaker extension DLL** (RECOMMENDED) **[PROPOSAL]**
- Build a C/C++ DLL exposing C-ABI functions GML can call via a GM **extension**.
- GM extension functions are limited to passing **doubles and strings**, and
  returning **doubles or strings**, plus an **async callback** mechanism
  (`Async - Social`/custom async events deliver a ds_map). **[VERIFIED — GM
  extension ABI]**
- Pattern: GML calls `mp_net_send(peerId, base64OrString)`; incoming packets and
  Steam callbacks are delivered to GML via the **Async System** event as ds_map
  payloads (the same mechanism GM's own HTTP/Steam events use).
- **Proven viable here:** DELTARUNE already loads native extension DLLs in
  Chapter 5 (`execute_program_pipe_x64.dll`), so the runtime supports this.
  **[VERIFIED]**
- The official **GameMaker Steamworks extension exists** and wraps lobbies +
  (older) networking; we may fork/extend it or write a focused one exposing
  `ISteamNetworkingSockets`. **[HYPOTHESIS — verify coverage of Sockets API]**

**How to inject an extension into a *modded* `data.win`:** the extension's DLL +
function table must be registered in the `EXTN` chunk and the DLL shipped beside
`data.win`. UndertaleModTool can add extension entries; alternatively a small
loader. **[HYPOTHESIS — exact UMT workflow to be validated in Phase 1.]**

### Option 2 — **External sidecar process + local IPC**
- A separate `.exe` (C#/C++/Rust) owns Steamworks; the game talks to it over
  localhost TCP/UDP/named pipe using GM's built-in `network_*` functions.
- Pros: keeps Steamworks out of the fragile extension/`data.win` boundary; easier
  to develop/debug; GM's `network_*` sockets are well supported.
- Cons: extra process to launch & lifecycle-manage; another failure point; must
  ship/configure the sidecar.
- Note: DELTARUNE's `execute_program_pipe_x64.dll` name suggests the game already
  spawns helper processes — a sidecar is not foreign to its design. **[HYPOTHESIS]**

### Option 3 — GM built-in Steam functions only
- GM's runtime exposes some `steam_*` functions (lobbies, achievements). But we
  don't build DELTARUNE in the GM IDE — we patch its `data.win` — so we only get
  whatever `steam_*` functions the **shipping DELTARUNE runtime** already
  includes. Coverage is unknown and likely insufficient for custom Sockets usage.
  **[HYPOTHESIS]** Not a primary path.

**[PROPOSAL]** Prototype **Option 1 (native extension)** first; keep **Option 2
(sidecar)** as the fallback if extension injection into `data.win` proves too
brittle. Decide at the end of Phase 1.

---

## 3. Connection lifecycle (host-authoritative star)
```
1. Host:  SteamAPI_Init → CreateLobby → SetLobbyData(version, chapter)
2. Host:  CreateListenSocketP2P(virtualPort)
3. Peer:  accept invite / RequestLobbyList → JoinLobby
4. Peer:  read lobby owner SteamID → ConnectP2P(owner, virtualPort)
5. Host:  SteamNetConnectionStatusChanged → AcceptConnection
6. Both:  handshake (protocol version check) → player registry assignment
7. Run:   fixed-tick state sync over reliable/unreliable lanes
8. Leave: ConnectionClosed callback → mark player disconnected → recovery flow
```

## 4. Distribution requirements
- Ship: modded `data.win` (patch form), the Steam extension DLL(s) and/or sidecar,
  `steam_appid.txt` (dev), and `steam_api64.dll` (if not relying on the host
  process's Steam). **[ASSUMPTION]**
- Players must own DELTARUNE and have Steam running. **[VERIFIED requirement]**
- We distribute **patches/scripts**, never original assets (see README legal).

## 5. Open questions → Phase 1 experiments
1. **[R-1]** Which AppID does our Steam context initialize under, given we don't
   own 1671210? (480 for dev; production TBD.)
2. Can we register a native extension into a patched `data.win` cleanly via UMT?
3. Does `ISteamNetworkingSockets` work from the extension async boundary at our
   required tick rate?
4. Lobby member metadata round-trip latency for character select.

## 6. Recommendation
- **Lobby:** `ISteamMatchmaking` (host = lobby owner).
- **Transport:** `ISteamNetworkingSockets`, P2P star to host, reliable+unreliable
  lanes, SDR for NAT.
- **Bridge:** native GM extension DLL (fallback: localhost sidecar).
- **Dev AppID:** 480 (Spacewar); production AppID is risk R-1 to resolve.
