/// obj_mp_remote — Create
/// A network-driven stand-in for another player, rendered as a real game-world
/// entity (NOT an overlay). One instance per visible remote player.
pid           = -1;
online        = true;
last_update   = current_time;

// Target (authoritative) transform from the network; x/y smooth toward it.
net_x         = x;
net_y         = y;
target_facing = 0;
target_move   = 0;
net_sprite    = -1;
net_image     = 0;
net_hp        = 92;

// Local smoothing: the sidecar already interpolates; we add a light local lerp
// to absorb the 60 Hz upsert cadence vs the game's frame rate. No input delay:
// this only affects the REMOTE avatar, never the local player.
smooth = 0.35;

depth = -y;   // DELTARUNE-style y-depth sorting so remotes occlude correctly
