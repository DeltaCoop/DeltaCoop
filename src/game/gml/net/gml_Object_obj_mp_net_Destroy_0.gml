/// obj_mp_net — Destroy
/// Release networking resources. (Using Destroy rather than CleanUp for broad
/// compatibility with how ImportGML attaches events.)
if (variable_instance_exists(id, "mp_socket")) network_destroy(mp_socket);
if (variable_instance_exists(id, "mp_sendbuf") && buffer_exists(mp_sendbuf)) buffer_delete(mp_sendbuf);
if (variable_global_exists("mp_remotes") && ds_exists(global.mp_remotes, ds_type_map)) ds_map_destroy(global.mp_remotes);
