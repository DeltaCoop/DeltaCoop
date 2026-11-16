# PHASE1_STEP1_FINDINGS.md — Resolving technical uncertainties

Date: 2026-11-16. Investigation before any game modification. Labels:
**[VERIFIED] / [ASSUMPTION] / [HYPOTHESIS] / [PROPOSAL]**.

---

## 1. Steam AppID 480 testing
- **[VERIFIED — standard practice]** AppID 480 (Spacewar) is the public Steam test
  app usable for lobbies + networking without owning a Steamworks app. Requirements
  to use it: Steam client **running**, a file `steam_appid.txt` containing `480`
  next to the executable that calls `SteamAPI_Init`, and a logged-in Steam account.
- **[HYPOTHESIS]** For a *native extension* running inside DELTARUNE, Steam is
  already initialized by the game under AppID **1671210**; we could piggyback on
  that context instead of 480. For a *sidecar*, the sidecar inits its own context
  under 480 (dev) — cleaner and independent of the game's Steam state.
- Production AppID question (R-1) remains open but does **not** block the PoC.

## 2. Steamworks SDK availability
- **[VERIFIED]** The official SDK is **not** on disk and is gated behind a
  Steamworks partner-account download.
- **[VERIFIED]** Alternative for the sidecar path: **Facepunch.Steamworks** (or
  Steamworks.NET) is a NuGet package that bundles `steam_api64.dll` and C#
  bindings — fetched by `dotnet restore`, no manual partner download. This is why
  the sidecar path is unblocked today.

## 3. GameMaker native extension loading
- **[VERIFIED]** The shipping DELTARUNE runner loads native extension DLLs
  (Chapter 5: `execute_program_pipe_x64.dll`, `shader_replace_simple_x64.dll`), so
  the runtime supports extensions in principle.
- **[VERIFIED]** Chapter 1's `data.win` has an **empty EXTN chunk** (0 extensions).
  Adding one means creating an `UndertaleExtension` + function definitions and
  shipping the DLL beside `data.win`.
- **[HYPOTHESIS — not yet proven]** That UMT can inject a *new* working extension
  into Chapter 1 and the runner will bind it. Chapter 5 shipping DLLs prove the
  runner *can* load extensions, **but not** that arbitrary UMT-injected extensions
  bind correctly (per the brief's warning). This is the main risk of the native
  path and must be validated empirically before relying on it.
- The bundled `MixMod.csx` references the extension API but is noted as
  non-functioning — a caution, not a template.

## 4. Native DLL integration with the target runtime
- **[VERIFIED]** MSVC C++ toolchain present:
  `C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Tools\MSVC\
  14.51.36231\bin\Hostx64\x64\cl.exe` + `vcvars64.bat`. We can compile x64 DLLs.
- GM extension ABI: C-exported functions passing **double/char\*** and returning
  **double/char\***, plus async events delivering a `ds_map`. Async delivery into a
  modded game requires the game to have an async-networking/social event path;
  feasible but another binding to validate. **[HYPOTHESIS]**

## 5. Localhost sidecar fallback — **viable and preferred for PoC** [VERIFIED/PROPOSAL]
- **[VERIFIED]** .NET 10 SDK present (`dotnet` 10.0.400) → a C# sidecar builds now.
- The game talks to the sidecar over **localhost UDP/TCP** using GameMaker's
  **built-in `network_*` functions**, which the standard runner includes — **no
  EXTN injection required**. This removes the single riskiest step (R-3) from the
  PoC. **[PROPOSAL]**
- DELTARUNE already spawns helper processes (`execute_program_pipe`), so a sidecar
  is consistent with the game's own design. **[ASSUMPTION]**
- **[HYPOTHESIS — the one PoC-critical thing to validate]** That GML compiled via
  `ImportGML.csx` can call `network_*` builtins not already referenced in Chapter
  1's FUNC table, and that the runner exposes the Async Networking event. If a
  builtin can't be added, fallback is a tiny synchronous poll via a file/pipe, or
  the native extension. To be proven in the first patch test.

## 6. UndertaleModTool CLI availability & compatibility
- **[VERIFIED]** Only the **GUI** build is present (`UndertaleModTool.exe`); no
  `UndertaleModCli.exe`.
- **[VERIFIED]** The GUI ships a rich script library incl. `ImportGML.csx`,
  `ImportAssembly.csx`, `Debug.csx`, `DisableDogcheck.csx`, `ShowRoomName.csx`, and
  Deltarune-specific scripts under `UTDR Scripts/`. Patches can be authored as
  `.csx` and run in the GUI.
- **[PROPOSAL]** For reproducibility, author all patches as committed `.csx` in
  `scripts/` so the build is documented regardless of CLI presence; obtain the
  matching CLI later for headless CI.

---

## Decision (recommended): **Sidecar transport for the PoC**
| Criterion | Sidecar (C#/.NET + Facepunch) | Native extension (C++) |
|---|---|---|
| Buildable today | **Yes** (.NET 10 present) | Needs Steamworks SDK download |
| Game-patch invasiveness | **Low** (GML `network_*` only) | High (EXTN injection, unproven) |
| Risk R-3 | **Avoided for PoC** | Front-and-center |
| Latency | +local IPC hop (negligible on loopback) | Lowest (in-process) |
| Distribution | extra process to ship/launch | single data.win + DLL |
| Debuggability | **High** (separate process, logs) | Harder |

**Recommendation:** build the PoC on the **sidecar**; keep the **native
extension** as the documented v2 optimization. The networking/protocol layer is
written **transport-agnostic**, so swapping later touches only the transport impl.

## PoC-critical validations still required (honest list)
1. GML `network_*` callable after `ImportGML` injection + Async Networking event
   works in the modded Chapter-1 runner. **(blocks the game↔sidecar link)**
2. Steam P2P between two sidecars over real internet (AppID 480).
3. Two physical machines (only one available now → loopback first, document rest).
