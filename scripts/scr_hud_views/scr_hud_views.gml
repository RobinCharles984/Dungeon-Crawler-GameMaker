enum HUD_STATE { EXPLORE, COMBAT, INVENTORY }

// Troca estado e controla abertura/fechamento automatico da gaveta
function hud_change_state(_hud, _new_state) {
    with (_hud) {
        if (hud_state == _new_state || is_animating) exit;

        if (_new_state == HUD_STATE.INVENTORY) {
            return_state          = hud_state;
            was_minimized_pre_inv = is_minimized;
        }

        var _came_from_min = (min_progress > 0.5);
        previous_hud_state = hud_state;
        hud_state          = _new_state;
        show_item_options  = false;
        show_skill_wheel   = false;
        reading_file       = undefined;

        if (_new_state == HUD_STATE.COMBAT || _new_state == HUD_STATE.INVENTORY) {
            is_minimized = false;
        } else if (_new_state == HUD_STATE.EXPLORE) {
            is_minimized = (previous_hud_state == HUD_STATE.INVENTORY) ? was_minimized_pre_inv : true;
        }

        if (_came_from_min) { anim_progress = 1; is_animating = false; }
        else                { anim_progress = 0; is_animating = true;  }
    }
}

// Dimensoes base do painel inferior
function hud_get_layout() {
    var _w  = display_get_gui_width();
    var _h  = display_get_gui_height();
    var _pw = _w / 1.15;
    var _ph = _h / 3;
    return { sw: _w, sh: _h, pw: _pw, ph: _ph, px: (_w - _pw) / 2, py: _h - _ph };
}

// Y atual interpolado entre aberto (0) e minimizado (1)
function hud_get_panel_y(_lay) {
    var _min_y = _lay.sh - (_lay.ph * min_peek_ratio);
    var _t     = clamp(min_progress, 0, 1);
    var _ease  = _t * _t * (3 - 2 * _t);
    return lerp(_lay.py, _min_y, _ease);
}

// Retorna retangulo exato de um slot (c, r) mapeado na matriz 8x3 do Spr_Inventory_Background
function hud_inv_get_slot_rect(_px, _py, _pw, _ph, _c, _r) {
    var _raw_x1 = _px + _pw * inv_col_bounds[_c];
    var _raw_x2 = _px + _pw * inv_col_bounds[_c + 1];
    var _raw_y1 = _py + _ph * inv_row_bounds[_r];
    var _raw_y2 = _py + _ph * inv_row_bounds[_r + 1];

    // Recuo interno para nunca cobrir as linhas desenhadas no sprite
    var _pad_x = max(4, (_raw_x2 - _raw_x1) * 0.08);
    var _pad_y = max(4, (_raw_y2 - _raw_y1) * 0.10);

    return {
        x1: _raw_x1 + _pad_x,
        y1: _raw_y1 + _pad_y,
        x2: _raw_x2 - _pad_x,
        y2: _raw_y2 - _pad_y
    };
}

// Atualiza gaveta, atalhos [I]/[ESC] e drag & drop (Contexto: Obj_HUD)
function hud_step() {
    var _dt = min(delta_time / 1000000, 0.05);

    var _target = is_minimized ? 1 : 0;
    if (min_progress < _target) min_progress = min(_target, min_progress + min_speed * _dt);
    if (min_progress > _target) min_progress = max(_target, min_progress - min_speed * _dt);

    if (is_animating) {
        anim_progress = min(1, anim_progress + anim_speed);
        if (anim_progress >= 1) is_animating = false;
    }
	
	// Atualiza notificacoes temporarias
    for (var i = array_length(toast_messages) - 1; i >= 0; i--) {
        toast_messages[i].timer -= _dt;
        if (toast_messages[i].timer <= 0) array_delete(toast_messages, i, 1);
    }

    // Verifica proximidade e interacao [E] com baus e corpos
    prop_update_interaction();

    // [ESC] fecha arquivo aberto ou sai do inventario
    if (keyboard_check_pressed(vk_escape)) {
        if (reading_file != undefined)            reading_file = undefined;
        else if (hud_state == HUD_STATE.INVENTORY) hud_change_state(id, return_state);
    }

    // [I] alterna inventario
    if (keyboard_check_pressed(ord("I")) && !is_animating) {
        if (hud_state == HUD_STATE.INVENTORY)    hud_change_state(id, return_state);
        else if (hud_state == HUD_STATE.EXPLORE) hud_change_state(id, HUD_STATE.INVENTORY);
    }

    // Drag & drop alinhado a matriz exata do sprite
    if (mouse_check_button_released(mb_left) && drag_slot != -1) {
        if (hud_state == HUD_STATE.INVENTORY && min_progress < 0.1) {
            var _lay   = hud_get_layout();
            var _cur_y = hud_get_panel_y(_lay);
            var _mx    = device_mouse_x_to_gui(0);
            var _my    = device_mouse_y_to_gui(0);
            var _hit   = -1;

            for (var r = 0; r < inv_rows && _hit == -1; r++) {
                for (var c = 0; c < inv_cols; c++) {
                    var _rc = hud_inv_get_slot_rect(_lay.px, _cur_y, _lay.pw, _lay.ph, c, r);
                    if (point_in_rectangle(_mx, _my, _rc.x1, _rc.y1, _rc.x2, _rc.y2)) {
                        _hit = r * inv_cols + c;
                        break;
                    }
                }
            }

            if (_hit != -1 && _hit != drag_slot) {
                var _tmp = inv_grid[_hit];
                inv_grid[_hit]      = inv_grid[drag_slot];
                inv_grid[drag_slot] = _tmp;
                selected_slot       = _hit;
            }
        }
        drag_slot = -1;
    }
}

// Orquestrador do Draw GUI (Contexto: Obj_HUD)
function hud_draw_gui() {
    if (!instance_exists(Obj_Player)) exit;
    d3d_set_fog(false, c_black, 1, 1);

    hover_tooltip = undefined; // Limpa tooltip do frame anterior

    var _lay   = hud_get_layout();
    var _cur_y = hud_get_panel_y(_lay);
    var _shk   = (hud_state == HUD_STATE.COMBAT && instance_exists(Obj_Battle))
        ? battle_vfx_get_shake(Obj_Battle)
        : { x: 0, y: 0 };
	
	// Efeitos de estado sobre a cena 3D (Desnorteado, Nocauteado, Congelado, Incendio)
    if (instance_exists(Obj_Battle)) {
        status_vfx_draw_world(Obj_Battle);
    }
	
    hud_draw_side_buttons(_lay, _cur_y);

    if (!is_animating) {
        hud_draw_panel(hud_state, _lay.px + _shk.x, _cur_y + _shk.y, _lay.pw, _lay.ph);
    } else {
        hud_draw_panel(previous_hud_state, _lay.px, _cur_y, _lay.pw, _lay.ph);
        var _slide_y = lerp(_lay.sh, _cur_y, ease_out_cubic(anim_progress));
        hud_draw_panel(hud_state, _lay.px, _slide_y, _lay.pw, _lay.ph);
    }

    if (hud_state != HUD_STATE.INVENTORY) {
        hud_draw_toggle_arrow(_lay, _cur_y + _shk.y);
    }

    if (min_progress > 0.25) {
        hud_draw_mini_bars(_lay, _cur_y + _shk.y);
    }

    // Icone seguindo mouse durante drag & drop
    if (drag_slot != -1 && inv_grid[drag_slot] != undefined && mouse_check_button(mb_left)) {
        var _mx = device_mouse_x_to_gui(0), _my = device_mouse_y_to_gui(0);
        draw_sprite_stretched(inv_grid[drag_slot].sprite, 0, _mx - 22, _my - 22, 44, 44);
    }

    if (variable_global_exists("show_minimap") && global.show_minimap) {
        hud_draw_minimap();
    }

    if (hud_state == HUD_STATE.COMBAT && instance_exists(Obj_Battle)) {
        battle_vfx_draw(Obj_Battle);
    }

    // Modal de leitura de arquivos de lore
    if (reading_file != undefined) {
        hud_draw_file_reader(_lay);
    }

    // Tooltip sempre por cima de todo o HUD
	hud_draw_prop_prompt(_lay);
    hud_draw_toasts(_lay);
	
	// Vinheta de Sangramento em volta da tela
    if (instance_exists(Obj_Battle)) {
        status_vfx_draw_overlay(Obj_Battle);
    }
	
    ui_draw_tooltip(hover_tooltip);
    ui_draw_brightness_overlay();
}

// Aba da setinha no topo do HUD
function hud_draw_toggle_arrow(_lay, _cur_y) {
    var _tw = 58, _th = 22;
    var _cx = _lay.px + (_lay.pw * 0.5);
    var _x1 = _cx - (_tw * 0.5), _y1 = _cur_y - _th;
    var _x2 = _cx + (_tw * 0.5), _y2 = _cur_y;

    var _mx    = device_mouse_x_to_gui(0), _my = device_mouse_y_to_gui(0);
    var _hover = point_in_rectangle(_mx, _my, _x1, _y1, _x2, _y2);
    var _top   = _hover ? make_color_rgb(70, 56, 42) : make_color_rgb(32, 25, 20);
    var _brd   = _hover ? c_yellow : make_color_rgb(155, 130, 95);
    var _col   = _hover ? c_yellow : c_white;

    draw_rectangle_color(_x1, _y1, _x2, _y2, _top, _top, c_black, c_black, false);
    draw_rectangle_color(_x1, _y1, _x2, _y2, _brd, _brd, _brd, _brd, true);

    var _mid_y = (_y1 + _y2) * 0.5;
    if (is_minimized) draw_triangle_color(_cx, _mid_y - 5, _cx - 8, _mid_y + 5, _cx + 8, _mid_y + 5, _col, _col, _col, false);
    else              draw_triangle_color(_cx, _mid_y + 5, _cx - 8, _mid_y - 5, _cx + 8, _mid_y - 5, _col, _col, _col, false);

    if (_hover && mouse_check_button_pressed(mb_left)) {
        is_minimized = !is_minimized;
        if (is_minimized) { show_skill_wheel = false; show_item_options = false; }
    }
}

// Barras compactas de HP e MP acima da faixa minimizada
function hud_draw_mini_bars(_lay, _cur_y) {
    var _p     = Obj_Player.stats;
    var _alpha = clamp((min_progress - 0.25) / 0.75, 0, 1);

    var _cx    = _lay.px + (_lay.pw * 0.5);
    var _bar_w = clamp(_lay.pw * 0.17, 125, 200);
    var _bar_h = 18;
    var _gap   = 42;
    var _by    = _cur_y - _bar_h - 3;

    draw_set_alpha(_alpha);

    // Vida a esquerda da seta
    var _hp_bx = _cx - _gap - _bar_w - 26;
    var _bw_hp = ui_draw_stat_badge(_hp_bx, _by, _bar_h, STAT_ICON.HP);
    ui_draw_bar(_hp_bx + _bw_hp + 4, _by, _bar_w, _bar_h, _p.life, _p.life_max, c_red, c_maroon, "Vida: " + string(_p.life) + "/" + string(_p.life_max));

    // Mana a direita da seta
    var _mp_bx = _cx + _gap;
    var _bw_mp = ui_draw_stat_badge(_mp_bx, _by, _bar_h, STAT_ICON.MP);
    ui_draw_bar(_mp_bx + _bw_mp + 4, _by, _bar_w, _bar_h, _p.mp, _p.mp_max, c_blue, c_navy, "Mana: " + string(_p.mp) + "/" + string(_p.mp_max));

    draw_set_alpha(1.0);
}

function hud_draw_side_buttons(_lay, _cur_y) {
    if (_cur_y > _lay.sh - 40) exit;

    var _sw = 105, _sh = 34;
    var _sx = min(_lay.px + _lay.pw + 10, _lay.sw - _sw - 5);
    var _y1 = _cur_y + 14;

    if (ui_draw_button(_sx, _y1, _sx + _sw, _y1 + _sh, "Config", c_dkgray, c_white)) {
        show_debug_message("Abrir Configuracoes");
    }
    if (ui_draw_button(_sx, _y1 + _sh + 10, _sx + _sw, _y1 + _sh * 2 + 10, "Desistir", c_maroon, c_white)) {
        game_restart();
    }
}

function hud_draw_panel(_state, _px, _py, _pw, _ph) {
    var _bg = (_state == HUD_STATE.COMBAT) ? bg_combat : ((_state == HUD_STATE.INVENTORY) ? bg_inventory : bg_explore);
    draw_sprite_stretched(_bg, 0, _px, _py, _pw, _ph);

    if (min_progress > 0.75) exit;

    switch (_state) {
        case HUD_STATE.EXPLORE:   hud_draw_explore(_px, _py, _pw, _ph); break;
        case HUD_STATE.COMBAT:    hud_draw_combat(_px, _py, _pw, _ph); break;
        case HUD_STATE.INVENTORY: hud_draw_inventory(_px, _py, _pw, _ph); break;
    }
}

// =====================================================================
// 1. MODO EXPLORAR: Personagem | Atributos | Skills | Equipamentos
// =====================================================================
function hud_draw_explore(_px, _py, _pw, _ph) {
    var _p = Obj_Player.stats;
    inv_ensure_equipped(_p);

    var _mx  = device_mouse_x_to_gui(0), _my = device_mouse_y_to_gui(0);
    var _pad = 14, _gap = 10;
    var _iy  = _py + _pad;
    var _ih  = _ph - (_pad * 2);
    var _uw  = _pw - (_pad * 2) - (_gap * 3); // Largura util dividida em 4 cartoes

    var _w1 = _uw * 0.32; // Personagem + Barras
    var _w2 = _uw * 0.17; // Atributos com badges
    var _w3 = _uw * 0.25; // Skills
    var _w4 = _uw * 0.26; // Equipamentos + Inventario

    var _x1 = _px + _pad;
    var _x2 = _x1 + _w1 + _gap;
    var _x3 = _x2 + _w2 + _gap;
    var _x4 = _x3 + _w3 + _gap;

    // --- CARTAO 1: PERSONAGEM E BARRAS COM BADGES ---
    ui_draw_card(_x1, _iy, _x1 + _w1, _iy + _ih);

    var _port = clamp(_ih - 24, 58, 92);
    var _brd  = make_color_rgb(175, 145, 95);
    draw_sprite_stretched(_p.portrait, 0, _x1 + 10, _iy + 12, _port, _port);
    draw_rectangle_color(_x1 + 10, _iy + 12, _x1 + 10 + _port, _iy + 12 + _port, _brd, _brd, _brd, _brd, true);

    var _tx = _x1 + 18 + _port;
    draw_text_color(_tx, _iy + 10, _p.name + " (" + _p.class_name + ")", c_white, c_white, c_white, c_white, 1);
    draw_text_color(_tx, _iy + 28, "Lvl " + string(_p.level), c_yellow, c_yellow, c_yellow, c_yellow, 1);

    var _m_col = _p.is_mantra ? c_aqua : c_gray;
    draw_text_color(_tx + 54, _iy + 28, _p.is_mantra ? "[MANTRA]" : "[SEM MANTRA]", _m_col, _m_col, _m_col, _m_col, 1);

    var _by   = _iy + 48, _bh = 17;
    var _bg_w = ui_draw_stat_badge(_tx, _by,            _bh, STAT_ICON.HP);
    ui_draw_stat_badge(_tx, _by + _bh + 5,       _bh, STAT_ICON.MP);
    ui_draw_stat_badge(_tx, _by + (_bh + 5) * 2, _bh, STAT_ICON.XP);

    var _bx    = _tx + _bg_w + 5;
    var _bar_w = (_x1 + _w1 - 10) - _bx;
    ui_draw_bar(_bx, _by,                 _bar_w, _bh, _p.life, _p.life_max, c_red,  c_maroon, "Vida: " + string(_p.life) + "/" + string(_p.life_max));
    ui_draw_bar(_bx, _by + _bh + 5,       _bar_w, _bh, _p.mp,   _p.mp_max,   c_blue, c_navy,   "Mana: " + string(_p.mp)   + "/" + string(_p.mp_max));
    ui_draw_bar(_bx, _by + (_bh + 5) * 2, _bar_w, _bh, _p.xp,   _p.xp_next,  c_lime, c_green,  "EXP: "  + string(_p.xp)   + "/" + string(_p.xp_next));

    // --- CARTAO 2: ATRIBUTOS COM BADGE ANTES DO NOME ---
    ui_draw_card(_x2, _iy, _x2 + _w2, _iy + _ih, "STATUS", c_yellow);
    var _sy = _iy + 28, _sp = max(19, (_ih - 34) / 5);

    var _stat_rows = [
        { stat: STAT_ICON.ATK,      text: "ATK: "  + string(_p.attack) },
        { stat: STAT_ICON.DEF,      text: "DEF: "  + string(_p.defense) },
        { stat: STAT_ICON.MAG,      text: "MAG: "  + string(_p.magic) },
        { stat: STAT_ICON.CRIT,     text: "CRIT: " + string(_p.crit_chance) + "%" },
        { stat: STAT_ICON.CRIT_DMG, text: "DANO: +" + string(_p.crit_rate)  + "%" }
    ];

    for (var i = 0; i < array_length(_stat_rows); i++) {
        var _row  = _stat_rows[i];
        var _ry   = _sy + (i * _sp);
        var _info = ui_get_stat_badge_info(_row.stat);
        var _bw   = ui_draw_stat_badge(_x2 + 8, _ry, 15, _row.stat);

        draw_set_valign(fa_middle);
        draw_text_color(_x2 + 8 + _bw + 6, _ry + 7.5, _row.text, _info.col, _info.col, _info.col, _info.col, 1);
        draw_set_valign(fa_top);
    }

    // --- CARTAO 3: SKILLS (hover mostra custo, escalonamento e descricao) ---
    ui_draw_card(_x3, _iy, _x3 + _w3, _iy + _ih, "SKILLS (passe o mouse)", c_yellow);
    var _n_sk  = array_length(_p.skills);
    var _sk_y0 = _iy + 28;
    var _sk_h  = min(26, (_ih - 36) / max(1, _n_sk) - 4);

    for (var s = 0; s < _n_sk; s++) {
        var _sk  = _p.skills[s];
        var _rx1 = _x3 + 8, _rx2 = _x3 + _w3 - 8;
        var _ry1 = _sk_y0 + s * (_sk_h + 4);
        var _ry2 = _ry1 + _sk_h;

        var _hov = point_in_rectangle(_mx, _my, _rx1, _ry1, _rx2, _ry2);
        var _bg  = _hov ? make_color_rgb(58, 46, 32) : make_color_rgb(28, 22, 18);
        var _sbr = _hov ? c_yellow : make_color_rgb(95, 76, 54);

        draw_rectangle_color(_rx1, _ry1, _rx2, _ry2, _bg, _bg, c_black, c_black, false);
        draw_rectangle_color(_rx1, _ry1, _rx2, _ry2, _sbr, _sbr, _sbr, _sbr, true);

        draw_set_valign(fa_middle);
        var _tc = _hov ? c_yellow : c_white;
        draw_text_color(_rx1 + 6, (_ry1 + _ry2) * 0.5, _sk.name, _tc, _tc, _tc, _tc, 1);
        draw_set_halign(fa_right);
        draw_text_color(_rx2 - 6, (_ry1 + _ry2) * 0.5, string(_sk.mp) + " MP", c_aqua, c_aqua, c_aqua, c_aqua, 1);
        draw_set_halign(fa_left);
        draw_set_valign(fa_top);

        if (_hov) {
            var _sk_sub  = "Custo: " + string(_sk.mp) + " MP";
            var _sk_stat = _sk[$ "stat"] ?? SKILL_STAT.NONE;
            var _sk_mult = _sk[$ "mult"] ?? 0;

            if (_sk_stat == SKILL_STAT.ATTACK && _sk_mult > 0) {
                _sk_sub += "  |  " + string_format(_sk_mult, 1, 2) + "x ATK (~" + string(round(_p.attack * _sk_mult)) + ")";
            } else if (_sk_stat == SKILL_STAT.MAGIC && _sk_mult > 0) {
                _sk_sub += "  |  " + string_format(_sk_mult, 1, 2) + "x MAG (~" + string(round(_p.magic * _sk_mult)) + ")";
            }

            hover_tooltip = {
                title: _sk.name,
                sub:   _sk_sub,
                desc:  _sk.desc,
                col:   c_yellow
            };
        }
    }

    // --- CARTAO 4: EQUIPAMENTOS ATIVOS + BOTAO INVENTARIO ---
    ui_draw_card(_x4, _iy, _x4 + _w4, _iy + _ih, "EQUIPADO", c_yellow);

    var _eq_defs = [
        { key: "weapon",    label: "Arma" },
        { key: "armor",     label: "Armadura" },
        { key: "accessory", label: "Acessorio" }
    ];

    var _btn_h  = 28;
    var _eq_top = _iy + 28;
    var _eq_h   = min(26, (_ih - 38 - _btn_h) / 3 - 4);

    for (var e = 0; e < 3; e++) {
        var _def  = _eq_defs[e];
        var _item = _p.equipped[$ _def.key];
        var _ex1  = _x4 + 8, _ex2 = _x4 + _w4 - 8;
        var _ey1  = _eq_top + e * (_eq_h + 4);
        var _ey2  = _ey1 + _eq_h;

        var _hov = point_in_rectangle(_mx, _my, _ex1, _ey1, _ex2, _ey2);
        var _bg  = _hov ? make_color_rgb(56, 44, 30) : make_color_rgb(26, 20, 16);
        var _ebr = (_item != undefined) ? ui_get_rarity_color(_item[$ "rarity"] ?? RARITY.COMMON) : make_color_rgb(80, 66, 50);
        if (_hov) _ebr = c_yellow;

        draw_rectangle_color(_ex1, _ey1, _ex2, _ey2, _bg, _bg, c_black, c_black, false);
        draw_rectangle_color(_ex1, _ey1, _ex2, _ey2, _ebr, _ebr, _ebr, _ebr, true);

        draw_set_valign(fa_middle);
        var _mid = (_ey1 + _ey2) * 0.5;
        if (_item != undefined) {
            var _ico  = _eq_h - 6;
            var _rcol = ui_get_rarity_color(_item[$ "rarity"] ?? RARITY.COMMON);
            draw_sprite_stretched(_item.sprite, 0, _ex1 + 4, _ey1 + 3, _ico, _ico);
            draw_text_color(_ex1 + _ico + 10, _mid, _item.name, _rcol, _rcol, _rcol, _rcol, 1);

            if (_hov) {
                hover_tooltip = {
                    title: _item.name,
                    sub:   "[" + item_get_type_label(_item) + "]",
                    stats: inv_get_item_stats_list(_item),
                    desc:  _item.desc + "\n(Clique para desequipar)",
                    col:   _rcol
                };
                if (mouse_check_button_pressed(mb_left)) inv_unequip_slot(id, _def.key);
            }
        } else {
            draw_text_color(_ex1 + 8, _mid, _def.label + ": Vazio", c_gray, c_gray, c_gray, c_gray, 1);
        }
        draw_set_valign(fa_top);
    }

    var _inv_y2 = _iy + _ih - 6;
    if (ui_draw_button(_x4 + 8, _inv_y2 - _btn_h, _x4 + _w4 - 8, _inv_y2, "Inventario [I]", c_dkgray, c_yellow)) {
        hud_change_state(id, HUD_STATE.INVENTORY);
    }
}

// =====================================================================
// 2. MODO COMBATE (com visual unificado de cartoes)
// =====================================================================
function hud_draw_combat(_px, _py, _pw, _ph) {
    if (!instance_exists(Obj_Battle)) exit;
    var _b = Obj_Battle;
    var _p = Obj_Player.stats;

    // Coluna esquerda: historico de combate
    var _lx = _px + 16, _ly = _py + 14, _lw = (_pw * 0.44) - 22, _lh = _ph - 28;
    ui_draw_card(_lx, _ly, _lx + _lw, _ly + _lh, "HISTORICO DA BATALHA", c_yellow);

    for (var m = 0; m < array_length(_b.log_messages); m++) {
        draw_text_ext_color(_lx + 10, _ly + 28 + (m * 18), _b.log_messages[m], 16, _lw - 20, c_white, c_white, c_white, c_white, 1);
    }

    // Coluna direita: status e acoes
    var _ax   = _lx + _lw + 12;
    var _ay   = _py + 14;
    var _aw   = (_px + _pw - 16) - _ax;
    var _half = (_aw - 10) / 2;

    ui_draw_card(_ax, _ay, _ax + _aw, _ay + _lh);

    // Cartao do jogador (pisca em vermelho ao levar dano)
    var _in_x    = _ax + 10, _in_y = _ay + 10;
    var _in_w    = _aw - 20;
    var _in_half = (_in_w - 12) / 2;
    var _p_blink = battle_vfx_player_is_blinking(_b);
    var _p_tint  = _p_blink ? c_red : c_white;

    draw_sprite_stretched_ext(_p.portrait, 0, _in_x, _in_y, 50, 50, _p_tint, _p_blink ? 0.65 : 1.0);
    draw_rectangle_color(_in_x, _in_y, _in_x + 50, _in_y + 50, _p_blink ? c_red : make_color_rgb(175, 145, 95), _p_blink ? c_red : make_color_rgb(175, 145, 95), _p_blink ? c_red : make_color_rgb(175, 145, 95), _p_blink ? c_red : make_color_rgb(175, 145, 95), true);

    var _pbx = _in_x + 56, _pbw = _in_half - 56;
    ui_draw_bar(_pbx, _in_y + 2,  _pbw, 17, _p.life, _p.life_max, c_red,  c_maroon, "HP " + string(_p.life) + "/" + string(_p.life_max));
    ui_draw_bar(_pbx, _in_y + 23, _pbw, 17, _p.mp,   _p.mp_max,   c_blue, c_navy,   "MP " + string(_p.mp)   + "/" + string(_p.mp_max));

    // Badges de estado do Jogador (sem contador visivel; rounds aparecem no hover)
    hud_draw_status_badges(_pbx, _in_y + 42, _pbw, status_collect_badges(_b, "player"));

    // Cartao do Inimigo
    var _ex = _in_x + _in_half + 12;
    draw_text_color(_ex, _in_y, _b.enemy_name, _b.is_flame ? c_orange : c_yellow, _b.is_flame ? c_orange : c_yellow, _b.is_flame ? c_orange : c_yellow, _b.is_flame ? c_orange : c_yellow, 1);

    var _hp_lbl = _b.is_flame ? "HP: ??? (IMORTAL)" : ("HP " + string(_b.enemy_hp) + "/" + string(_b.enemy_hp_max));
    ui_draw_bar(_ex, _in_y + 20, _in_half, 16, _b.enemy_hp, _b.enemy_hp_max, c_red, c_maroon, _hp_lbl);

    // Mostra MP do O de Ontem e posiciona os badges abaixo
    var _e_tag_y = _in_y + 42;
    if (_b.is_yesterday && _b.enemy_mp_max > 0) {
        ui_draw_bar(_ex, _in_y + 38, _in_half, 14, _b.enemy_mp, _b.enemy_mp_max, c_blue, c_navy, "MP " + string(_b.enemy_mp) + "/" + string(_b.enemy_mp_max));
        _e_tag_y = _in_y + 55;
    }

    hud_draw_status_badges(_ex, _e_tag_y, _in_half, status_collect_badges(_b, "enemy"));

    // Area de acoes (da folga extra quando o O de Ontem exibe barra de MP)
    var _act_top = (_b.is_yesterday && _b.enemy_mp_max > 0) ? (_in_y + 75) : (_in_y + 64);

    if (_b.state == BATTLE_STATE.VICTORY) {
        if (ui_draw_button(_in_x, _act_top + 10, _in_x + _in_w, _act_top + 52, "CONCLUIR BATALHA", c_dkgray, c_lime)) {
            global.active_enemy = noone;
            instance_destroy(_b);
            hud_change_state(id, HUD_STATE.EXPLORE);
        }
    } else if (_b.state == BATTLE_STATE.DEFEAT) {
        if (ui_draw_button(_in_x, _act_top + 10, _in_x + _in_w, _act_top + 52, "VOLTAR AO MENU", c_maroon, c_white)) {
            instance_destroy(_b);
            room_goto(Room_MainMenu);
        }
    } else if (_b.state == BATTLE_STATE.PLAYER_TURN) {
        var _bw  = (_in_w - 10) / 2, _bh = 28;
        var _b1y = _act_top;
        var _b2y = _b1y + 34;

        if (ui_draw_button(_in_x,            _b1y, _in_x + _bw,  _b1y + _bh, "Atacar",      c_dkgray, c_white))  battle_player_attack(_b);
        if (ui_draw_button(_in_x + _bw + 10, _b1y, _in_x + _in_w,_b1y + _bh, "Defender",    c_dkgray, c_white))  battle_player_defend(_b);
        if (ui_draw_button(_in_x,            _b2y, _in_x + _bw,  _b2y + _bh, "Habilidades", c_dkgray, c_yellow)) { show_skill_wheel = !show_skill_wheel; show_item_options = false; }
        if (ui_draw_button(_in_x + _bw + 10, _b2y, _in_x + _in_w,_b2y + _bh, "Usar Item",   c_dkgray, c_aqua))   hud_change_state(id, HUD_STATE.INVENTORY);
        if (ui_draw_button(_in_x,       _b2y + 34, _in_x + _in_w,_b2y + 58,  "Fugir",       c_maroon, c_white))  battle_player_flee(_b);

        if (show_skill_wheel) {
            var _n_sk = array_length(_p.skills);
            var _skw  = 290, _skh = 38 + (_n_sk * 28);
            var _sky  = _py - _skh - 10;
            var _mx   = device_mouse_x_to_gui(0), _my = device_mouse_y_to_gui(0);

            ui_draw_card(_in_x, _sky, _in_x + _skw, _sky + _skh, "HABILIDADES", c_yellow);
            for (var s = 0; s < _n_sk; s++) {
                var _sk  = _p.skills[s];
                var _sby = _sky + 28 + (s * 28);
                var _col = (_p.mp >= _sk.mp) ? c_yellow : c_gray;

                if (point_in_rectangle(_mx, _my, _in_x + 8, _sby, _in_x + _skw - 8, _sby + 24)) {
                    hover_tooltip = { title: _sk.name, sub: hud_get_skill_subtitle(_sk, _p), desc: _sk.desc, col: c_yellow };
                }
                if (ui_draw_button(_in_x + 8, _sby, _in_x + _skw - 8, _sby + 24, _sk.name + " (" + string(_sk.mp) + " MP)", c_dkgray, _col)) {
                    battle_player_skill(_b, _sk);
                    show_skill_wheel = false;
                }
            }
        }
    } else {
        var _wait_txt = "TURNO DE " + string_upper(_b.enemy_name) + "...";
        if (_b.state == BATTLE_STATE.COMBO_WAIT)                                                _wait_txt = "EXECUTANDO COMBO...";
        else if (_b.state == BATTLE_STATE.WAIT_ROUND_END || _b.state == BATTLE_STATE.ROUND_END) _wait_txt = "EFEITOS DO ROUND...";

        ui_draw_card(_in_x, _act_top + 12, _in_x + _in_w, _act_top + 52);
        draw_set_halign(fa_center); draw_set_valign(fa_middle);
        draw_text_color(_in_x + _in_w * 0.5, _act_top + 32, _wait_txt, c_yellow, c_yellow, c_yellow, c_yellow, 1);
        draw_set_halign(fa_left); draw_set_valign(fa_top);
    }
}

// =====================================================================
// 3. MODO INVENTARIO: Alinhado exatamente a matriz 8x3 da imagem
// =====================================================================
function hud_draw_inventory(_px, _py, _pw, _ph) {
    var _mx    = device_mouse_x_to_gui(0), _my = device_mouse_y_to_gui(0);
    var _click = mouse_check_button_pressed(mb_left);

    // Barra superior externa (nao tampa nenhuma das 24 celulas do sprite)
    var _hdr_h = 30;
    var _hdr_y = _py - _hdr_h - 2;
    ui_draw_card(_px, _hdr_y, _px + _pw, _py - 2);

    var _used = 0;
    for (var k = 0; k < array_length(inv_grid); k++) if (inv_grid[k] != undefined) _used++;
    draw_text_color(_px + 12, _hdr_y + 7, "INVENTARIO (" + string(_used) + "/" + string(inv_cols * inv_rows) + ")", c_yellow, c_yellow, c_yellow, c_yellow, 1);

    if (ui_draw_button(_px + _pw - 110, _hdr_y + 3, _px + _pw - 6, _py - 5, "Voltar [I]", c_dkgray, c_white)) {
        hud_change_state(id, return_state);
    }

    // Grade 8x3 mapeada nas celulas da arte
    var _sel_rect = undefined;
    for (var r = 0; r < inv_rows; r++) {
        for (var c = 0; c < inv_cols; c++) {
            var _idx  = r * inv_cols + c;
            var _rc   = hud_inv_get_slot_rect(_px, _py, _pw, _ph, c, r);
            var _item = inv_grid[_idx];
            var _hov  = point_in_rectangle(_mx, _my, _rc.x1, _rc.y1, _rc.x2, _rc.y2);

            if (_idx == selected_slot) _sel_rect = _rc;

            // Realce de hover ou slot selecionado
            if (_hov || (show_item_options && _idx == selected_slot)) {
                draw_set_alpha(_hov ? 0.28 : 0.20);
                draw_rectangle_color(_rc.x1, _rc.y1, _rc.x2, _rc.y2, c_yellow, c_yellow, c_yellow, c_yellow, false);
                draw_set_alpha(1.0);
                draw_rectangle_color(_rc.x1, _rc.y1, _rc.x2, _rc.y2, c_yellow, c_yellow, c_yellow, c_yellow, true);
            }

            // Desenha o item centralizado na celula + indicador de raridade
            if (_item != undefined && drag_slot != _idx) {
                var _cw      = _rc.x2 - _rc.x1, _ch = _rc.y2 - _rc.y1;
                var _sz      = min(_cw, _ch) - 6;
                var _rcol    = ui_get_rarity_color(_item[$ "rarity"] ?? RARITY.COMMON);
                var _can_use = inv_can_class_use(_item, Obj_Player.stats.class_id);

                // Tinge de vermelho escuro itens bloqueados para a classe atual
                var _tint  = _can_use ? c_white : make_color_rgb(180, 70, 70);
                var _alpha = _can_use ? 1.0 : 0.65;

                draw_sprite_stretched_ext(_item.sprite, 0, _rc.x1 + (_cw - _sz) * 0.5, _rc.y1 + (_ch - _sz) * 0.5, _sz, _sz, _tint, _alpha);
                draw_rectangle_color(_rc.x1 + 2, _rc.y1 + 2, _rc.x1 + 7, _rc.y1 + 7, _rcol, _rcol, _rcol, _rcol, false);

                // Marca discreta "X" no canto inferior direito se bloqueado
                if (!_can_use) {
                    draw_text_color(_rc.x2 - 12, _rc.y2 - 16, "X", c_red, c_red, c_red, c_red, 1);
                }
            }

            // Tooltip no hover com tipo + status verticais com badges
            if (_hov && _item != undefined && drag_slot == -1 && reading_file == undefined) {
                var _can_use  = inv_can_class_use(_item, Obj_Player.stats.class_id);
                var _cls_line = (_item.type != ITEM_TYPE.FILE)
                    ? ("\nClasses: " + inv_get_classes_label(_item) + (_can_use ? "" : " (Bloqueado)"))
                    : "";

                hover_tooltip = {
                    title: _item.name,
                    sub:   "[" + item_get_type_label(_item) + "]",
                    stats: inv_get_item_stats_list(_item),
                    desc:  _item.desc + _cls_line,
                    col:   _can_use ? ui_get_rarity_color(_item[$ "rarity"] ?? RARITY.COMMON) : c_red
                };
            }

            // Clique seleciona e inicia drag
            if (_click && _hov) {
                if (_item != undefined) {
                    selected_slot     = _idx;
                    show_item_options = true;
                    drag_slot         = _idx;
                } else {
                    show_item_options = false;
                }
            }
        }
    }

    // Menu flutuante de acoes (posicionado ACIMA do inventario, nunca tampando os slots)
    if (show_item_options && selected_slot != -1 && inv_grid[selected_slot] != undefined) {
        var _sel = inv_grid[selected_slot];
        var _mw  = 240, _mh = 76;
        var _anchor_x = (_sel_rect != undefined) ? _sel_rect.x1 : (_px + 20);
        var _mx1 = clamp(_anchor_x, _px, _px + _pw - _mw);
        var _my1 = _hdr_y - _mh - 6;

        ui_draw_card(_mx1, _my1, _mx1 + _mw, _my1 + _mh, _sel.name, ui_get_rarity_color(_sel[$ "rarity"] ?? RARITY.COMMON));

        var _can_use  = inv_can_class_use(_sel, Obj_Player.stats.class_id);
        var _is_equip = (_sel.type == ITEM_TYPE.WEAPON || _sel.type == ITEM_TYPE.EQUIPMENT);
        var _is_file  = (_sel.type == ITEM_TYPE.FILE);
        var _is_key   = (_sel.type == ITEM_TYPE.CONSUMABLE && (_sel[$ "key_type"] ?? KEY_TYPE.NONE) != KEY_TYPE.NONE);

        var _lbl     = !_can_use ? "Bloqueado" : (_is_equip ? "Equipar" : (_is_file ? "Ler Arquivo" : (_is_key ? "Chave" : "Usar")));
        var _btn_col = (!_can_use || _is_key) ? c_gray : c_yellow;

        if (ui_draw_button(_mx1 + 10, _my1 + 36, _mx1 + 125, _my1 + 66, _lbl, c_dkgray, _btn_col)) {
            if (!_can_use) {
                hud_add_toast("Exclusivo para: " + inv_get_classes_label(_sel), c_red);
            } else if (_is_file) {
                item_open_file(id, _sel);
            } else if (_is_equip) {
                inv_equip_from_slot(id, selected_slot);
            } else if (!_is_key) {
                if (return_state == HUD_STATE.COMBAT && instance_exists(Obj_Battle)) {
                    battle_player_item(Obj_Battle, selected_slot);
                    hud_change_state(id, HUD_STATE.COMBAT);
                } else {
                    inv_use_item_explore(id, selected_slot);
                }
            }
            show_item_options = false;
        }

        if (ui_draw_button(_mx1 + 125, _my1 + 34, _mx1 + _mw - 10, _my1 + 64, "Descartar", c_maroon, c_white)) {
            inv_grid[selected_slot] = undefined;
            show_item_options       = false;
        }
    }
}

// Janela simples de leitura para itens do tipo FILE
function hud_draw_file_reader(_lay) {
    var _fw = 460, _fh = 220;
    var _fx = (_lay.sw - _fw) * 0.5;
    var _fy = (_lay.sh - _fh) * 0.35;

    ui_draw_card(_fx, _fy, _fx + _fw, _fy + _fh, reading_file.name, c_yellow);
    draw_text_ext_color(_fx + 14, _fy + 34, reading_file.content, 18, _fw - 28, c_white, c_white, c_white, c_white, 1);

    if (ui_draw_button(_fx + _fw - 110, _fy + _fh - 38, _fx + _fw - 12, _fy + _fh - 10, "Fechar", c_dkgray, c_white)) {
        reading_file = undefined;
    }
}

function hud_draw_minimap() {
    if (!instance_exists(Obj_Builder) || !ds_exists(Obj_Builder.grid, ds_type_grid)) exit;

    var _sc = 3, _ox = 20, _oy = 20;
    var _gw = ds_grid_width(Obj_Builder.grid);
    var _gh = ds_grid_height(Obj_Builder.grid);

    draw_set_alpha(0.8);
    draw_rectangle_color(_ox - 2, _oy - 2, _ox + _gw * _sc + 2, _oy + _gh * _sc + 2, c_black, c_black, c_black, c_black, false);
    draw_set_alpha(1.0);
    draw_rectangle_color(_ox - 2, _oy - 2, _ox + _gw * _sc + 2, _oy + _gh * _sc + 2, c_white, c_white, c_white, c_white, true);

    for (var _yy = 0; _yy < _gh; _yy++) {
        for (var _xx = 0; _xx < _gw; _xx++) {
            var _cell = Obj_Builder.grid[# _xx, _yy];
            if (_cell == Obj_Builder.CELL_VOID) continue;

            var _col = c_dkgray;
            if (_cell == Obj_Builder.CELL_FLOOR) {
                var _b = Obj_Builder.biome_grid[# _xx, _yy];
                if (_b == BIOME.SEWER)        _col = make_color_rgb(30, 80, 30);
                else if (_b == BIOME.CAVE)    _col = make_color_rgb(90, 50, 20);
                else if (_b == BIOME.DUNGEON) _col = make_color_rgb(60, 30, 80);
            }
            var _cx = _ox + _xx * _sc, _cy = _oy + _yy * _sc;
            draw_rectangle_color(_cx, _cy, _cx + _sc - 1, _cy + _sc - 1, _col, _col, _col, _col, false);
        }
    }

    var _cw = Obj_Builder.cell_width, _ch = Obj_Builder.cell_height;
    with (Obj_Enemy) {
        if (!is_dead) {
            var _ex = _ox + (x div _cw) * _sc, _ey = _oy + (y div _ch) * _sc;
            draw_rectangle_color(_ex, _ey, _ex + _sc - 1, _ey + _sc - 1, c_red, c_red, c_red, c_red, false);
        }
    }
	with (Obj_Prop) {
        if (!is_opened) {
            var _px = _ox + (x div _cw) * _sc, _py = _oy + (y div _ch) * _sc;
            var _col = (prop_type == PROP.CHEST_SPECIAL) ? c_fuchsia : ((prop_type == PROP.CHEST_NORMAL) ? c_lime : c_ltgray);
            draw_rectangle_color(_px, _py, _px + _sc - 1, _py + _sc - 1, _col, _col, _col, _col, false);
        }
    }
    if (instance_exists(Obj_Player)) {
        var _px = _ox + (Obj_Player.x div _cw) * _sc, _py = _oy + (Obj_Player.y div _ch) * _sc;
        draw_rectangle_color(_px, _py, _px + _sc - 1, _py + _sc - 1, c_yellow, c_yellow, c_yellow, c_yellow, false);
    }
    if (instance_exists(Obj_Exit)) {
        var _xx = _ox + (Obj_Exit.x div _cw) * _sc, _xy = _oy + (Obj_Exit.y div _ch) * _sc;
        draw_rectangle_color(_xx, _xy, _xx + _sc - 1, _xy + _sc - 1, c_white, c_white, c_white, c_white, false);
    }
}

function hud_get_skill_subtitle(_sk, _p) {
    var _sub  = "Custo: " + string(_sk.mp) + " MP";
    var _stat = _sk[$ "stat"] ?? SKILL_STAT.NONE;
    var _mult = _sk[$ "mult"] ?? 0;

    if (_stat == SKILL_STAT.ATTACK && _mult > 0) {
        _sub += "  |  " + string_format(_mult, 1, 2) + "x ATK (~" + string(round(_p.attack * _mult)) + ")";
    } else if (_stat == SKILL_STAT.MAGIC && _mult > 0) {
        _sub += "  |  " + string_format(_mult, 1, 2) + "x MAG (~" + string(round(_p.magic * _mult)) + ")";
    }
    return _sub;
}

// Adiciona notificacao temporaria no topo da tela (ex: itens coletados ou bau trancado)
function hud_add_toast(_text, _col = c_white) {
    if (!instance_exists(Obj_HUD)) exit;
    array_push(Obj_HUD.toast_messages, { text: _text, col: _col, timer: 2.8, max_time: 2.8 });
    if (array_length(Obj_HUD.toast_messages) > 5) array_delete(Obj_HUD.toast_messages, 0, 1);
    show_debug_message("[LOOT] " + _text);
}

// Caixa de interacao [E] quando o jogador esta perto de um Bau ou Corpo
function hud_draw_prop_prompt(_lay) {
    if (nearby_prop == noone || !instance_exists(nearby_prop) || hud_state != HUD_STATE.EXPLORE) exit;

    var _d    = nearby_prop.prop_data;
    var _req  = _d.required_key;
    var _main = "[E] " + _d.action_label + " " + _d.name;
    var _sub  = "";
    var _scol = c_ltgray;

    if (_req != KEY_TYPE.NONE) {
        var _has = (prop_find_key_slot(id, _req) >= 0);
        _sub  = _has ? ("Consome: " + prop_get_key_name(_req)) : ("Trancado - Requer " + prop_get_key_name(_req));
        _scol = _has ? c_lime : c_red;
    }

    var _bw = 290;
    var _bh = (_sub != "") ? 52 : 34;
    var _bx = (_lay.sw - _bw) * 0.5;
    var _by = (_lay.sh * 0.62) - (_bh * 0.5);

    ui_draw_card(_bx, _by, _bx + _bw, _by + _bh);
    draw_set_halign(fa_center);
    draw_text_color(_bx + _bw * 0.5, _by + 8, _main, c_yellow, c_yellow, c_yellow, c_yellow, 1);
    if (_sub != "") {
        draw_text_color(_bx + _bw * 0.5, _by + 28, _sub, _scol, _scol, _scol, _scol, 1);
    }
    draw_set_halign(fa_left);
}

// Pilha de notificacoes no canto superior direito com fade out suave
function hud_draw_toasts(_lay) {
    var _n = array_length(toast_messages);
    if (_n == 0) exit;

    var _tw = 320, _th = 26;
    var _tx = _lay.sw - _tw - 16;
    var _ty = 16;

    for (var i = 0; i < _n; i++) {
        var _m = toast_messages[i];
        var _a = clamp(_m.timer / 0.6, 0, 1); // Faz fade nos ultimos 0.6s
        var _y = _ty + i * (_th + 6);

        draw_set_alpha(0.85 * _a);
        draw_rectangle_color(_tx, _y, _tx + _tw, _y + _th, c_black, c_black, make_color_rgb(18, 14, 12), make_color_rgb(18, 14, 12), false);
        draw_set_alpha(_a);
        draw_rectangle_color(_tx, _y, _tx + _tw, _y + _th, _m.col, _m.col, _m.col, _m.col, true);
        draw_text_color(_tx + 10, _y + 5, _m.text, _m.col, _m.col, _m.col, _m.col, _a);
    }
    draw_set_alpha(1.0);
}

// Renderiza os estados ativos lado a lado (sprite se existir, senao etiqueta limpa sem numero de turnos)
function hud_draw_status_badges(_x, _y, _max_w, _badges) {
    var _n = array_length(_badges);
    if (_n == 0) exit;

    var _mx    = device_mouse_x_to_gui(0);
    var _my    = device_mouse_y_to_gui(0);
    var _cur_x = _x;
    var _cur_y = _y;
    var _h     = 17;
    var _gap   = 4;

    for (var i = 0; i < _n; i++) {
        var _st      = _badges[i];
        var _has_spr = (_st.sprite != -1 && sprite_exists(_st.sprite));
        var _w       = _has_spr ? _h : (string_width(_st.label) + 10);

        // Quebra de linha automatica se houver muitos estados ao mesmo tempo
        if (_cur_x > _x && (_cur_x + _w) > (_x + _max_w)) {
            _cur_x  = _x;
            _cur_y += _h + 3;
        }

        var _x2  = _cur_x + _w;
        var _y2  = _cur_y + _h;
        var _hov = point_in_rectangle(_mx, _my, _cur_x, _cur_y, _x2, _y2);
        var _brd = _hov ? c_white : _st.col;

        // Fundo escuro + borda colorida do estado
        draw_set_alpha(_hov ? 0.95 : 0.80);
        draw_rectangle_color(_cur_x, _cur_y, _x2, _y2, make_color_rgb(18, 14, 12), make_color_rgb(18, 14, 12), c_black, c_black, false);
        draw_set_alpha(1.0);
        draw_rectangle_color(_cur_x, _cur_y, _x2, _y2, _brd, _brd, _brd, _brd, true);

        if (_has_spr) {
            draw_sprite_stretched(_st.sprite, 0, _cur_x + 1, _cur_y + 1, _h - 2, _h - 2);
        } else {
            draw_set_halign(fa_center);
            draw_set_valign(fa_middle);
            draw_text_color((_cur_x + _x2) * 0.5, (_cur_y + _y2) * 0.5, _st.label, _st.col, _st.col, _st.col, _st.col, 1);
            draw_set_halign(fa_left);
            draw_set_valign(fa_top);
        }

        // Hover mostra a quantidade de rounds e a explicacao do estado
        if (_hov) {
            hover_tooltip = {
                title: _st.title,
                sub:   _st.sub,
                desc:  _st.desc,
                col:   _st.col
            };
        }

        _cur_x += _w + _gap;
    }
}