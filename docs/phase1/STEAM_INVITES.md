# Steam invitations — research + implementation (Step B)

## The question
Will `SteamFriends.ActivateGameOverlayInviteDialog(lobby)` show the Steam overlay
invite dialog when called from our **separate sidecar process** (not the game)?

## Verified answer: NO (tested by running)
A `steamprobe` command initialises Steam in the sidecar and checks the overlay:

```
[probe] IsOverlayEnabled() = False
[probe] lobby <id>; calling ActivateGameOverlayInviteDialog...  (no overlay appears)
[probe] friend count (immediate) = <N>     # enumeration works
[probe] InviteUserToLobby(lobby, friendId) is available and does NOT require the overlay
```

Why it cannot work from the sidecar:
1. **The sidecar is a headless console process** with no D3D/GL/Vulkan window for Steam
   to hook, so the overlay has nothing to render into — `IsOverlayEnabled()` is `False`.
2. Even in the **game** process, the overlay belongs to the appid the game runs as
   (DELTARUNE = **1671210**), while our lobby lives under the sidecar's appid
   (**480 / Spacewar**). The game's overlay would not target our lobby.

So the overlay path is a dead end for this sidecar architecture.

## What we implemented instead (no overlay needed)
Verified working primitives from the probe: friend enumeration and `InviteUserToLobby`.

- **Sidecar** (`SteamManager`): `GetOnlineFriends()` (name + SteamID + online),
  `InviteToLobby(friendId)` = `SteamMatchmaking.InviteUserToLobby(lobby, friend)`, and a
  `GameLobbyJoinRequested_t` callback that records the lobby to auto-join when a friend
  accepts an invite.
- **Game↔sidecar link**: the sidecar pushes the online-friends list to the game
  (`SFriends`); the game menu lists them; pressing a number sends `GInvite <steamId>`;
  the sidecar invites that friend. An accepted invite makes the sidecar auto-join
  (treated like a JOIN), no copy-paste.
- **In-game menu (F2, host)**: shows "Invite a friend (press its number)" with online
  friends 1–9.

## AppID 480 (Spacewar) limitations — honest list
Development uses the public test app **480**. Under it:

1. **Generic identity.** Everyone shows as "playing Spacewar"; rich presence and the
   game name in the invite are generic, not "DeltaCoop".
2. **Invites only reach a friend who is already running our sidecar.** A Steam invite
   for appid 480 tells the friend's Steam to join/launch *Spacewar*. There is no install
   association from 480 to our files, so if the friend is **not** already running the
   DeltaCoop sidecar (`steammenu`) under 480, accepting the invite will not launch our
   mod. `GameLobbyJoinRequested_t` only fires inside a process running as that appid —
   which is our sidecar — so auto-join works **only while the sidecar is running**.
3. **Copy-paste lobby id remains the reliable path** under 480 (Step A). Invites are a
   convenience that assumes both sides already launched the package.
4. A real **production AppID** (risk R-1) would fix identity, install association, and
   the invite/launch UX. Until then, invites are best-effort.

## Verified by RUNNING vs not
- **Verified (one machine):** overlay is unavailable from the sidecar
  (`IsOverlayEnabled()=False`); friend enumeration returns real friends; the sidecar
  pushes the friends list to the game and the in-game menu parses + renders it without
  crashing while hosting a real lobby.
- **NOT verified (needs a second Steam account/machine):** actually sending an invite to
  a friend and that friend accepting + auto-joining. `InviteToLobby` and the
  `GameLobbyJoinRequested_t` handler are wired and compile, but were deliberately not
  fired at a real person. This is part of the two-machine test (`TWO_MACHINE_TEST.md`).
