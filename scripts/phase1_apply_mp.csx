// phase1_apply_mp.csx — DeltaCoop Phase 1 patch (STAGED; review before running)
// Run inside UndertaleModTool (GUI): File > Open chapter1_windows\data.win (a COPY!),
// then Scripts > Run other script... > this file.
//
// What it does:
//   1. Imports the DeltaCoop GML (auto-creates obj_mp_net + obj_mp_remote and their
//      events from the gml_Object_<obj>_<Event>.gml code-entry names).
//   2. Marks obj_mp_net persistent so it survives room changes.
//   3. Places one obj_mp_net instance into a test room so networking boots.
//
// SAFETY: never run this on the ORIGINAL data.win. Work on a copy; a verified
// backup already exists in backups/chapter1/. See docs/phase1/BUILD_AND_INSTALL.md.
//
// [VALIDATION NEEDED] confirmed-in-UMT items are marked below. This script is
// written against the modern UTMT scripting API (ImportGMLString helper).

using System;
using System.IO;
using UndertaleModLib.Models;

EnsureDataLoaded();

// --- locate the GML source relative to this script (scripts/ -> ../src/game/gml) ---
string scriptDir = Path.GetDirectoryName(ScriptPath);
string gmlRoot = Path.GetFullPath(Path.Combine(scriptDir, "..", "src", "game", "gml"));
if (!Directory.Exists(gmlRoot))
    throw new Exception("GML source not found at: " + gmlRoot);

// Import order: scripts/helpers first (none yet), then object event code entries.
// ImportGMLString parses the code-entry name and creates the object + event.
string[] files = Directory.GetFiles(gmlRoot, "gml_*.gml", SearchOption.AllDirectories);
Array.Sort(files);

int imported = 0;
foreach (string f in files)
{
    string name = Path.GetFileNameWithoutExtension(f);   // e.g. gml_Object_obj_mp_net_Create_0
    string code = File.ReadAllText(f);
    try
    {
        ImportGMLString(name, code);   // auto-creates object + event binding
        imported++;
        ScriptMessage("imported " + name);
    }
    catch (Exception e)
    {
        throw new Exception("Failed importing " + name + ":\n" + e.Message);
    }
}

// --- make obj_mp_net persistent ---
var netObj = Data.GameObjects.ByName("obj_mp_net");
if (netObj == null) throw new Exception("obj_mp_net was not created by import");
netObj.Persistent = true;

// --- place obj_mp_net into a test room ---
// Default target: the first room in the room order. CHANGE THIS to a known
// playable room (e.g. a Chapter 1 overworld room) after inspecting room names
// in UMT. Because obj_mp_net is persistent, placing it in an early room is enough.
string TEST_ROOM = ""; // "" => use Data.Rooms[0]; otherwise set a room name.
UndertaleRoom room = (TEST_ROOM == "") ? Data.Rooms[0] : Data.Rooms.ByName(TEST_ROOM);
if (room == null) throw new Exception("Target room not found: " + TEST_ROOM);

bool already = false;
foreach (var go in room.GameObjects) if (go.ObjectDefinition == netObj) { already = true; break; }
if (!already)
{
    var inst = new UndertaleRoom.GameObject
    {
        X = 0, Y = 0,
        ObjectDefinition = netObj,
        InstanceID = Data.GeneralInfo.LastObj++,
    };
    room.GameObjects.Add(inst);
    ScriptMessage("placed obj_mp_net in room: " + room.Name.Content);
}

ChangeSelection(netObj);
ScriptMessage($"DeltaCoop Phase 1 patch done. Imported {imported} code entries.\n" +
    "Next: save as a NEW data.win (keep the original!), drop the sidecar + mp_config.txt\n" +
    "beside it, and launch two instances per docs/phase1/BUILD_AND_INSTALL.md.");
