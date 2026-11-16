# ENVIRONMENT_AUDIT.md

**Audit date:** 2026-11-16
**Machine:** Windows 11 IoT Enterprise LTSC 2024 (10.0.26100)
**Auditor:** DeltaCoop engineering (automated inspection)

Legend: **[VERIFIED]** directly observed · **[ASSUMPTION]** strong inference ·
**[HYPOTHESIS]** unconfirmed · **[PROPOSAL]** recommended action.

---

## 1. DELTARUNE installation

**[VERIFIED]**
- Path: `C:\Program Files (x86)\Steam\steamapps\common\DELTARUNE`
- Steam **AppID 1671210**, depot 1671212, **build 24484059**, language english,
  size on disk ≈ 889 MB (from `appmanifest_1671210.acf`).
- Layout:
  ```
  DELTARUNE\
    DELTARUNE.exe           7,179,264 bytes   (launcher / chapter-select runner)
    data.win                2,953,218 bytes   (launcher game — "SURVEY_PROGRAM" menu)
    options.ini
    mus\                                        (shared music?)
    chapter1_windows\data.win    13,072,876
    chapter2_windows\data.win    66,949,110
    chapter3_windows\data.win   126,284,402
    chapter4_windows\data.win   132,041,918
    chapter5_windows\data.win   165,423,612
    chapter5_windows\execute_program_pipe_x64.dll   125,440
    chapter5_windows\shader_replace_simple_x64.dll  153,600
  ```

**Interpretation [ASSUMPTION]:** DELTARUNE is a *multi-executable* game. The root
`DELTARUNE.exe` + root `data.win` is the chapter-select shell; each chapter is a
**separate GameMaker game** with its own `data.win`. The launcher boots the
chosen chapter's data file. This means **each chapter must be modded
independently** — there is no single monolithic game image.

**[VERIFIED] — significant:** `chapter5_windows` ships two **GameMaker native
extension DLLs** (`execute_program_pipe_x64.dll`, `shader_replace_simple_x64.dll`).
This proves the shipping game already loads native C/C++ extensions, so our Steam
networking native extension approach is compatible with the retail runtime.

---

## 2. GameMaker runtime (the number that drives every modding decision)

**[VERIFIED]** via `tools/winparse.py` reading each chapter's `GEN8` chunk:

| File | First chunk | Bytecode version | GEN8 name |
|---|---|---|---|
| chapter1 | GEN8 | **17** | DELTARUNE |
| chapter2 | GEN8 | **17** | DELTARUNE |
| chapter3 | GEN8 | **17** | DELTARUNE |
| chapter4 | GEN8 | **17** | DELTARUNE |
| chapter5 | GEN8 | **17** | DELTARUNE |
| root     | GEN8 | **17** | DELTARUNE |

- **Bytecode version 17** corresponds to the **GameMaker Studio 2.3+** VM family
  (the "2.3" struct/function rewrite). The `GEN8` numeric version field reads
  `2.0.0.0`, which is a placeholder DELTARUNE ships and is **not** the real
  runtime version — bytecode 17 is the reliable signal. **[VERIFIED]**
- All chapters share the same bytecode version → **one modding toolchain and one
  VM dialect** covers the whole game. **[VERIFIED]**
- The data files contain a `CODE` chunk (VM bytecode) — e.g. Chapter 1 `CODE` is
  1.65 MB — so the game ships as **VM, not YYC**. This is essential: UTMT can
  decompile/recompile VM bytecode but **cannot** patch a YYC (native-compiled)
  build. DELTARUNE being VM is what makes this project feasible. **[VERIFIED]**

### Chapter data-chunk inventory (Chapter 1, representative) **[VERIFIED]**
```
GEN8 784      OPTN 88      LANG 24      EXTN 8       SOND 6,056
SPRT 147,352  BGND 9,608   SCPT 8,312   GLOB 1,240   SHDR 8
FONT 178,216  OBJT 145,784 ROOM 1,866,216  TPAG 78,248  TGIN 4,792
CODE 1,656,072  VARI 103,576  FUNC 34,168  STRG 522,200
TXTR 1,933,784  AUDO 6,375,940
```
Counts: **353 objects, 147 rooms, 1093 sprites, 692 scripts, 151 sounds** (Ch1).
Chapter 2: 1328 objects, 278 rooms, 3382 sprites, 1649 scripts.
Root launcher: 17 objects, 3 rooms, 237 scripts.

---

## 3. Modding & development tools

| Tool | Status | Details |
|---|---|---|
| **UndertaleModTool** | **[VERIFIED] present** | `C:\projects\DeltaCoop\UndertaleModTool\UndertaleModTool.exe` (165 KB launcher) + `UndertaleModLib.dll`, `Underanalyzer.dll` (modern decompiler), `.NET cor3` runtime bundled. **GUI build only — no `UndertaleModCli.exe`.** |
| **GameMaker IDE** | **[VERIFIED] present** | **GameMaker LTS 2026**, version **2026.0.0.16** (registry `GameMaker-LTS2026`). ⚠️ Its runtime ≠ DELTARUNE's shipping runtime; useful for building standalone native extensions / prototyping, not for rebuilding DELTARUNE. |
| **Python** | **[VERIFIED]** | 3.14.7 via PyManager (`C:\Program Files\PyManager\python.exe`). Used for `tools/winparse.py`. |
| **Git** | **[VERIFIED]** | 2.55.0.windows.3 (`C:\Program Files\Git\cmd\git.exe`). Repo initialized. |
| **VS Code** | **[VERIFIED]** | `code` CLI on PATH. |
| **Steamworks SDK** | **[VERIFIED] absent** | Not found on disk. Must be downloaded from the Steamworks partner site (requires a Steamworks account). See `STEAM_NETWORKING_ANALYSIS.md`. **[PROPOSAL]** fetch into `tools/steamworks_sdk/` (gitignored). |
| **UMT CLI** | **[VERIFIED] absent** | Only the GUI ships. See gap below. |
| C/C++ toolchain | **[HYPOTHESIS] unconfirmed** | Needed to build the Steam native extension DLL. Presence of MSVC/VS Build Tools not yet checked. **[PROPOSAL]** verify before Phase 1. |

### Tooling gaps to resolve before Phase 1
1. **No UMT CLI** → headless/scripted patching isn't available out of the box.
   Options: (a) download the matching `UndertaleModCli` build, (b) drive the GUI's
   script runner interactively, (c) continue using our own `tools/winparse.py` for
   read-only extraction and script via UMT's `.csx` scripts in the GUI.
   **[PROPOSAL]** adopt (a) for reproducible builds; keep (c) for research.
2. **No Steamworks SDK** → required for lobby + networking. Download gated behind
   a Steam partner account.
3. **C/C++ build tools** unverified → required for the native extension.

---

## 4. Save data on disk **[VERIFIED]**

Location: `C:\Users\<user>\AppData\Local\DELTARUNE\`
```
filech1_0 … filech1_9     per-chapter save slots (ch1 ≈ 41 KB, ch2–5 ≈ 12 KB)
dr.ini                    global cross-chapter flags (4.5 KB)
config_N.ini, keyconfig_N.ini, true_config.ini
steam_autocloud.vdf       Steam Cloud sync manifest
vacationmemories.png      (in-game artifact)
```
- Save files are **plain line-delimited positional value lists** (confirmed by
  reading the first lines of a slot: line 1–2 are chosen character names, then
  integer flags). This matches the Undertale/DELTARUNE `scr_save`/`scr_load`
  convention. Full analysis in `SAVE_SYSTEM.md`.
- Slot `_9` appears to be an auto/quick slot. **[HYPOTHESIS]**
- **Privacy:** real save contents (including personal names) are *not* copied
  into this repo. `.gitignore` blocks `filech*`, `dr.ini`, `*.ini`.

---

## 5. Policy & safety posture

- **[VERIFIED]** `.gitignore` blocks `*.win`, assets, and save files — no
  copyrighted content can enter Git.
- **[PROPOSAL]** Before any `data.win` patching (Phase 1+), copy the original
  chapter `data.win` into `backups/` (gitignored) with a checksum manifest.
- **[VERIFIED]** No game files were modified during this audit (read-only).

---

## 6. Net conclusion

The environment is **favorable**:
- Game is **VM bytecode 17 (GMS 2.3+)** → fully moddable with UndertaleModTool.
- Game **already loads native extensions** → Steam networking DLL is viable.
- All core tools present except the Steamworks SDK and (to confirm) a C/C++
  toolchain.
- The multi-`data.win` chapter structure means per-chapter patching, which also
  cleanly scopes our chapter-by-chapter compatibility work.
