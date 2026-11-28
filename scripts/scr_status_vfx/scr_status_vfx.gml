// Inicializa intensidades (0..1) e relogio de animacao dos efeitos de tela (Contexto: Obj_Battle)
function status_vfx_init() {
    status_vfx_alpha = array_create(STATUS.COUNT, 0);
    status_vfx_time  = 0;
}

// Atualiza fade suave de cada estado conforme player_status (chamado em battle_vfx_step)
function status_vfx_step(_b, _dt) {
    with (_b) {
        if (!variable_instance_exists(id, "status_vfx_alpha")) status_vfx_init();

        status_vfx_time += _dt;
        var _fade_speed  = 3.0; // Transicao suave (~0.33s)

        for (var i = 0; i < STATUS.COUNT; i++) {
            var _target = (player_status[i].turns > 0) ? 1.0 : 0.0;
            if (status_vfx_alpha[i] < _target) {
                status_vfx_alpha[i] = min(_target, status_vfx_alpha[i] + _fade_speed * _dt);
            } else if (status_vfx_alpha[i] > _target) {
                status_vfx_alpha[i] = max(_target, status_vfx_alpha[i] - _fade_speed * _dt);
            }
        }
    }
}

// Helper reutilizavel: desenha vinheta com degrade real ate alpha 0 no centro
function status_vfx_draw_vignette(_sw, _sh, _mx, _my, _col, _alpha) {
    if (_alpha <= 0.005) exit;

    draw_primitive_begin(pr_trianglestrip);
    draw_vertex_color(0,          0,          _col, _alpha); draw_vertex_color(_mx,       _my,       _col, 0);
    draw_vertex_color(_sw,        0,          _col, _alpha); draw_vertex_color(_sw - _mx, _my,       _col, 0);
    draw_vertex_color(_sw,        _sh,        _col, _alpha); draw_vertex_color(_sw - _mx, _sh - _my, _col, 0);
    draw_vertex_color(0,          _sh,        _col, _alpha); draw_vertex_color(_mx,       _sh - _my, _col, 0);
    draw_vertex_color(0,          0,          _col, _alpha); draw_vertex_color(_mx,       _my,       _col, 0);
    draw_primitive_end();
}

// Efeitos aplicados sobre o mundo 3D (chamado no INICIO de hud_draw_gui, antes dos paineis)
function status_vfx_draw_world(_b) {
    if (!instance_exists(_b) || !variable_instance_exists(_b, "status_vfx_alpha")) exit;

    var _sw = display_get_gui_width();
    var _sh = display_get_gui_height();
    var _t  = _b.status_vfx_time;

    // 1. DESNORTEADO: visao turva + duplicada
    var _a_dis = _b.status_vfx_alpha[STATUS.DISORIENTED];
    if (_a_dis > 0.01 && surface_exists(application_surface)) {
        status_vfx_draw_disoriented(_sw, _sh, _t, _a_dis);
    }

    // 2. NOCAUTEADO: visao fragmentada
    var _a_stun = _b.status_vfx_alpha[STATUS.STUN];
    if (_a_stun > 0.01 && surface_exists(application_surface)) {
        status_vfx_draw_stun(_sw, _sh, _t, _a_stun);
    }

    // 3. CONGELADO: toda a visao levemente azulada
    var _a_frz = _b.status_vfx_alpha[STATUS.FROZEN];
    if (_a_frz > 0.01) {
        var _ice_col = make_color_rgb(80, 175, 255);
        draw_set_alpha(0.24 * _a_frz);
        draw_rectangle_color(0, 0, _sw, _sh, _ice_col, _ice_col, make_color_rgb(45, 130, 225), make_color_rgb(45, 130, 225), false);
        draw_set_alpha(1.0);

        // Borda gelada sutil para reforcar o clima frio
        status_vfx_draw_vignette(_sw, _sh, _sw * 0.14, _sh * 0.16, make_color_rgb(175, 230, 255), 0.28 * _a_frz);
    }

    // 4. INCENDIO: mancha laranja subindo da base ate um pouco acima da metade da tela
    var _a_burn = _b.status_vfx_alpha[STATUS.BURN];
    if (_a_burn > 0.01) {
        status_vfx_draw_burn(_sw, _sh, _t, _a_burn);
    }
}

// Efeitos que envolvem toda a moldura da tela (chamado DEPOIS dos paineis em hud_draw_gui)
function status_vfx_draw_overlay(_b) {
    if (!instance_exists(_b) || !variable_instance_exists(_b, "status_vfx_alpha")) exit;

    var _sw = display_get_gui_width();
    var _sh = display_get_gui_height();
    var _t  = _b.status_vfx_time;

    // 5. SANGRAMENTO: vinheta vermelha piscando lentamente em volta
    var _a_bld = _b.status_vfx_alpha[STATUS.BLEED];
    if (_a_bld > 0.01) {
        var _pulse = 0.5 + 0.5 * sin(_t * 2.4); // Pulsacao lenta
        var _alpha = lerp(0.18, 0.62, _pulse) * _a_bld;
        var _mx    = _sw * lerp(0.14, 0.22, _pulse);
        var _my    = _sh * lerp(0.16, 0.25, _pulse);

        status_vfx_draw_vignette(_sw, _sh, _mx, _my, make_color_rgb(175, 12, 18), _alpha);
    }
}

// --- IMPLEMENTACOES ESPECIFICAS ---

// Visao turva (micro-desfoque em 4 direcoes) + visao duplicada oscilando
function status_vfx_draw_disoriented(_sw, _sh, _t, _a) {
    // Camada turva (blur leve sem shader)
    var _blur = 4.5 * _a;
    var _ba   = 0.22 * _a;
    draw_surface_stretched_ext(application_surface,  _blur,      0, _sw, _sh, c_white, _ba);
    draw_surface_stretched_ext(application_surface, -_blur,      0, _sw, _sh, c_white, _ba);
    draw_surface_stretched_ext(application_surface,      0,  _blur, _sw, _sh, c_white, _ba);
    draw_surface_stretched_ext(application_surface,      0, -_blur, _sw, _sh, c_white, _ba);

    // Camada duplicada (duas copias deslocadas em sentidos opostos)
    var _dx = (15 + sin(_t * 2.6) * 8) * _a;
    var _dy = (cos(_t * 1.9) * 5) * _a;
    var _da = 0.36 * _a;
    draw_surface_stretched_ext(application_surface,  _dx,  _dy, _sw, _sh, make_color_rgb(245, 235, 255), _da);
    draw_surface_stretched_ext(application_surface, -_dx, -_dy, _sw, _sh, make_color_rgb(235, 250, 255), _da);
}

// Visao fragmentada em blocos irregulares desalinhados + linhas de fratura
function status_vfx_draw_stun(_sw, _sh, _t, _a) {
    var _surf_w = surface_get_width(application_surface);
    var _surf_h = surface_get_height(application_surface);
    if (_surf_w <= 0 || _surf_h <= 0) exit;

    var _sx = _sw / _surf_w;
    var _sy = _sh / _surf_h;

    // Cortes irregulares por linha para simular vidro/visao quebrada
    static _rows_x = [
        [0.00, 0.23, 0.52, 0.78, 1.00],
        [0.00, 0.32, 0.59, 0.85, 1.00],
        [0.00, 0.18, 0.45, 0.73, 1.00],
        [0.00, 0.29, 0.62, 0.82, 1.00]
    ];
    static _rows_y = [0.00, 0.26, 0.53, 0.77, 1.00];

    // Fundo escuro aparece nas frestas entre os fragmentos deslocados
    draw_set_alpha(0.55 * _a);
    draw_rectangle_color(0, 0, _sw, _sh, c_black, c_black, c_black, c_black, false);
    draw_set_alpha(1.0);

    var _shard = 0;
    for (var r = 0; r < 4; r++) {
        var _u_y1 = _rows_y[r];
        var _u_y2 = _rows_y[r + 1];
        var _cols = _rows_x[r];

        for (var c = 0; c < array_length(_cols) - 1; c++) {
            var _u_x1 = _cols[c];
            var _u_x2 = _cols[c + 1];

            // Direcao de deslocamento radial a partir do centro + leve vibracao
            var _cx  = (_u_x1 + _u_x2) * 0.5 - 0.5;
            var _cy  = (_u_y1 + _u_y2) * 0.5 - 0.5;
            var _jit = sin(_t * 7.0 + _shard * 1.9) * 3.0;
            var _ox  = (_cx * 28.0 + cos(_shard * 2.7) * 9.0 + _jit) * _a;
            var _oy  = (_cy * 24.0 + sin(_shard * 3.1) * 7.0) * _a;

            var _src_x = _u_x1 * _surf_w;
            var _src_y = _u_y1 * _surf_h;
            var _src_w = (_u_x2 - _u_x1) * _surf_w;
            var _src_h = (_u_y2 - _u_y1) * _surf_h;

            var _dst_x = _u_x1 * _sw + _ox;
            var _dst_y = _u_y1 * _sh + _oy;
            var _dst_w = (_u_x2 - _u_x1) * _sw;
            var _dst_h = (_u_y2 - _u_y1) * _sh;

            // Variacao leve de brilho entre fragmentos
            var _tint = ((_shard mod 2) == 0) ? c_white : make_color_rgb(225, 225, 235);
            draw_surface_part_ext(application_surface, _src_x, _src_y, _src_w, _src_h, _dst_x, _dst_y, _sx, _sy, _tint, _a);

            // Borda de fratura ao redor de cada fragmento
            draw_set_alpha(0.32 * _a);
            draw_rectangle_color(_dst_x, _dst_y, _dst_x + _dst_w, _dst_y + _dst_h, c_white, c_white, c_ltgray, c_ltgray, true);
            draw_set_alpha(1.0);

            _shard++;
        }
    }

    // Linhas diagonais de rachadura irradiando do centro da visao
    var _mid_x = _sw * 0.5;
    var _mid_y = _sh * 0.42;
    draw_set_alpha(0.35 * _a);
    draw_line_color(_mid_x, _mid_y, _sw * 0.12, _sh * 0.08, c_white, c_black);
    draw_line_color(_mid_x, _mid_y, _sw * 0.88, _sh * 0.14, c_white, c_black);
    draw_line_color(_mid_x, _mid_y, _sw * 0.06, _sh * 0.65, c_white, c_black);
    draw_line_color(_mid_x, _mid_y, _sw * 0.94, _sh * 0.70, c_white, c_black);
    draw_set_alpha(1.0);
}

// Mancha laranja ondulante subindo da base ate um pouco acima da metade da tela (~40% do topo)
function status_vfx_draw_burn(_sw, _sh, _t, _a) {
    var _segs  = 18;
    var _c_bot = make_color_rgb(255, 70,  10);
    var _c_mid = make_color_rgb(255, 135, 20);
    var _c_top = make_color_rgb(255, 195, 55);

    var _a_bot = 0.62 * _a;
    var _a_mid = 0.36 * _a;

    // Faixa inferior (base da tela -> terco inferior)
    draw_primitive_begin(pr_trianglestrip);
    for (var i = 0; i <= _segs; i++) {
        var _u  = i / _segs;
        var _x  = _u * _sw;
        var _ym = _sh * 0.72 + sin(_u * 9.0 + _t * 3.2) * 14 + cos(_u * 15.0 - _t * 2.1) * 7;

        draw_vertex_color(_x, _sh, _c_bot, _a_bot);
        draw_vertex_color(_x, _ym, _c_mid, _a_mid);
    }
    draw_primitive_end();

    // Faixa superior (terco inferior -> pouco acima da metade da tela, sumindo em alpha 0)
    draw_primitive_begin(pr_trianglestrip);
    for (var i = 0; i <= _segs; i++) {
        var _u  = i / _segs;
        var _x  = _u * _sw;
        var _ym = _sh * 0.72 + sin(_u * 9.0 + _t * 3.2) * 14 + cos(_u * 15.0 - _t * 2.1) * 7;
        var _yt = _sh * 0.42 + sin(_u * 7.5 - _t * 4.0) * 24 + cos(_u * 13.0 + _t * 2.7) * 12;

        draw_vertex_color(_x, _ym, _c_mid, _a_mid);
        draw_vertex_color(_x, _yt, _c_top, 0);
    }
    draw_primitive_end();
}