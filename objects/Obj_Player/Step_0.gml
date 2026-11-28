/// Step_0.gml
if (keyboard_check_pressed(ord("R"))) room_restart();
if (keyboard_check_pressed(ord("M"))) global.show_minimap = !global.show_minimap;

if (player_update_flee()) {
    player_reset_move_hold();
    exit;
}

if (instance_exists(Obj_HUD) && Obj_HUD.hud_state != HUD_STATE.EXPLORE) {
    player_reset_move_hold();
    exit;
}

player_handle_movement();
player_update_fog();