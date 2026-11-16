# Steam P2P transport — setup & status

The sidecar can run its peer link over **Steam P2P** instead of loopback UDP, so two
players connect over the internet through Steam. Built with **Steamworks.NET
2024.8.0** (NuGet). Code: `src/sidecar/Steam/SteamNet.cs` (`SteamManager` +
`SteamP2PTransport : ITransport`), wired via the `steamhost` / `steamjoin` commands.

## Status (2026-11-16)
- ✅ **Implemented & compiles.** `SteamP2PTransport` implements the same `ITransport`
  as the UDP transport, so nothing above the transport layer changed.
- ✅ **Steam init + lobby creation validated live** on AppID 480:
  `Steam initialized as <name> (<steamid>)` → `LOBBY CREATED id=...`.
- ⏳ **Actual P2P packet exchange between two peers is NOT yet tested** — it needs a
  second machine (or a second Steam account). Single-machine P2P-to-self is not a
  meaningful test. This is the final two-machine step.

## Requirements to run Steam mode
1. **Steam running** and logged in.
2. **`steam_appid.txt`** containing `480` (Spacewar, the public test app) next to the
   sidecar exe / in its working directory. (Production will need a real AppID — see
   risk R-1 in `research/TECHNICAL_RISKS.md`.)
3. **`steam_api64.dll`** next to the sidecar — **must be a third-party
   redistributable** that exports the flat API (`SteamAPI_ISteamClient_*`).
   - ⚠️ **Gotcha (verified):** Valve's own game builds (e.g. CS2, Deadlock) ship a
     `steam_api64.dll` that is MISSING the flat-API entry points, so
     `SteamAPI.Init()` throws `EntryPointNotFoundException`
     (`SteamAPI_ISteamClient_GetISteamGameSearch`). Use a dll from a third-party
     Steamworks.NET/Facepunch game, or the official Steamworks SDK redistributable.
   - For development here we used the redistributable shipped with a third-party
     Steam game. For a clean setup, download the **Steamworks SDK** (matches
     Steamworks.NET 2024.8.0 = SDK ~1.60) and copy its
     `redistributable_bin/win64/steam_api64.dll`.
   - The dll is **gitignored** — never commit Valve's redistributable.

## Run it (two machines, each owns DELTARUNE)
Machine A (host):
```
dotnet DeltaCoopSidecar.dll steamhost --game-port 27060
# prints: LOBBY CREATED id=<LOBBYID>
```
Machine B (client):
```
dotnet DeltaCoopSidecar.dll steamjoin --lobby <LOBBYID> --game-port 27060
```
Then launch the patched game on each machine (env `DELTACOOP_PORT=27060`). The
sidecars relay over Steam P2P; the game↔sidecar link is unchanged from loopback.

## How peer resolution works
- **Host:** creates a `FriendsOnly` lobby, prints its id, and learns the client's
  SteamID from the first inbound P2P session request (auto-accepted).
- **Client:** joins the lobby by id, reads `GetLobbyOwner` as the host SteamID, and
  sends its first `HELLO` there (re-sent until the handshake completes).
- Transport uses the classic `ISteamNetworking` P2P (simple, stable). A later pass
  can move to `ISteamNetworkingSockets` + SDR (NAT traversal, encryption) behind the
  same `ITransport` with no gameplay changes.

## Next steps
1. Two-machine test (or two Steam accounts) to validate real P2P + NAT traversal.
2. Lobby invites via `SteamFriends.ActivateGameOverlayInviteDialog` (friends UI).
3. Resolve production AppID (R-1).
4. Optional: upgrade to NetworkingSockets/SDR for reliability lanes + relay.
