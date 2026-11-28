// Zera o temporizador de passo continuo (Contexto: Obj_Player)
function player_reset_move_hold() {
    move_hold_dir     = 0;
    move_hold_timer   = 0;
    move_is_repeating = false;
}

// Movimento com toque simples + passo continuo apos 0.75s (Contexto: Obj_Player)
function player_handle_movement() {
    if (!instance_exists(Obj_Builder)) exit;

    var _dt = min(delta_time / 1000000, 0.05);
    var _cw = Obj_Builder.cell_width, _ch = Obj_Builder.cell_height;
    var _gw = ds_grid_width(Obj_Builder.grid), _gh = ds_grid_height(Obj_Builder.grid);

    var _step_size = 32;
    var _margin    = 12;

    // Rotacao permanece por toque simples
    var _left  = keyboard_check_pressed(vk_left)  || keyboard_check_pressed(ord("A"));
    var _right = keyboard_check_pressed(vk_right) || keyboard_check_pressed(ord("D"));
    if (_left)  target_dir -= 90;
    if (_right) target_dir += 90;

    // Captura toque inicial e estado de tecla segurada
    var _up_press   = keyboard_check_pressed(vk_up)   || keyboard_check_pressed(ord("W"));
    var _down_press = keyboard_check_pressed(vk_down) || keyboard_check_pressed(ord("S"));
    var _up_held    = keyboard_check(vk_up)           || keyboard_check(ord("W"));
    var _down_held  = keyboard_check(vk_down)         || keyboard_check(ord("S"));

    var _press_sign = _up_press - _down_press;
    var _hold_sign  = _up_held  - _down_held;
    var _move_sign  = 0;

    if (_press_sign != 0) {
        // 1. Primeiro passo imediato no clique e inicia contagem do hold
        _move_sign        = _press_sign;
        move_hold_dir     = _press_sign;
        move_hold_timer   = 0;
        move_is_repeating = false;
    } else if (_hold_sign != 0 && _hold_sign == move_hold_dir) {
        // 2. Continua segurando a mesma direcao
        move_hold_timer += _dt;

        if (!move_is_repeating) {
            if (move_hold_timer >= move_hold_delay) {
                move_is_repeating = true;
                move_hold_timer   = 0;
                _move_sign        = _hold_sign;
            }
        } else if (move_hold_timer >= move_repeat_rate) {
            move_hold_timer -= move_repeat_rate;
            _move_sign       = _hold_sign;
        }
    } else {
        // 3. Soltou a tecla ou apertou frente+tras juntos
        player_reset_move_hold();
    }

    // Aplica deslocamento com checagem de colisao nos 4 cantos
    if (_move_sign != 0) {
        var _nx = target_x + round(lengthdir_x(_step_size * _move_sign, target_dir));
        var _ny = target_y + round(lengthdir_y(_step_size * _move_sign, target_dir));

        var _c1x = floor((_nx - _margin) / _cw), _c1y = floor((_ny - _margin) / _ch);
        var _c2x = floor((_nx + _margin) / _cw), _c2y = floor((_ny + _margin) / _ch);

        var _can_move =
            (_c1x >= 0 && _c2x < _gw && _c1y >= 0 && _c2y < _gh) &&
            (Obj_Builder.grid[# _c1x, _c1y] == Obj_Builder.CELL_FLOOR) &&
            (Obj_Builder.grid[# _c2x, _c1y] == Obj_Builder.CELL_FLOOR) &&
            (Obj_Builder.grid[# _c1x, _c2y] == Obj_Builder.CELL_FLOOR) &&
            (Obj_Builder.grid[# _c2x, _c2y] == Obj_Builder.CELL_FLOOR);

        if (_can_move) {
            target_x = _nx;
            target_y = _ny;
        }
    }
}

// Desliza o jogador ate a celula de fuga; retorna true enquanto estiver recuando (Contexto: Obj_Player)
function player_update_flee() {
    if (!is_fleeing) return false;

    if (x < flee_target_x) x = min(x + flee_speed, flee_target_x);
    if (x > flee_target_x) x = max(x - flee_speed, flee_target_x);
    if (y < flee_target_y) y = min(y + flee_speed, flee_target_y);
    if (y > flee_target_y) y = max(y - flee_speed, flee_target_y);

    target_x = x;
    target_y = y;

    if (x == flee_target_x && y == flee_target_y) is_fleeing = false;
    return true;
}

// Interpola cor e alcance do fog conforme o bioma atual (Contexto: Obj_Player)
function player_update_fog() {
    if (!instance_exists(Obj_Builder)) exit;

    var _gx = x div Obj_Builder.cell_width;
    var _gy = y div Obj_Builder.cell_height;

    if (_gx >= 0 && _gx < ds_grid_width(Obj_Builder.biome_grid) &&
        _gy >= 0 && _gy < ds_grid_height(Obj_Builder.biome_grid)) {
        var _b = global.biomes[Obj_Builder.biome_grid[# _gx, _gy]];
        current_fog_color = merge_color(current_fog_color, _b.fog_color, 0.05);
        current_fog_start = lerp(current_fog_start, _b.fog_start, 0.05);
        current_fog_end   = lerp(current_fog_end,   _b.fog_end,   0.05);
    }
}

// Interpola transform e aplica a camera 3D (Contexto: Obj_Player)
function player_update_camera() {
    dir += angle_difference(target_dir, dir) * 0.15;
    x    = lerp(x, target_x, 0.15);
    y    = lerp(y, target_y, 0.15);

    var _vx = lengthdir_x(64, dir);
    var _vy = lengthdir_y(64, dir);
    d3d_set_projection(x, y, z, x + _vx, y + _vy, z, 0, 0, -1);
    d3d_set_fog(true, current_fog_color, current_fog_start, current_fog_end);
}