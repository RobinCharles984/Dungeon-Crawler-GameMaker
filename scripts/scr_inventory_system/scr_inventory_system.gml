function inv_ensure_equipped(_p) {
    if (!variable_struct_exists(_p, "equipped")) {
        _p.equipped = { weapon: undefined, armor: undefined, accessory: undefined };
    }
}

// Soma (_sign = 1) ou remove (_sign = -1) bonus do equipamento nos stats
function inv_apply_item_stats(_p, _item, _sign) {
    if (_item == undefined) exit;
    _p.attack      += (_item[$ "attack"]      ?? 0) * _sign;
    _p.defense     += (_item[$ "defense"]     ?? 0) * _sign;
    _p.magic       += (_item[$ "magic"]       ?? 0) * _sign;
    _p.crit_chance += (_item[$ "crit_chance"] ?? 0) * _sign;
}

// Mapeia ITEM_TYPE / EQUIP_TYPE para o slot de stats.equipped
function inv_get_equip_slot_key(_item) {
    if (_item.type == ITEM_TYPE.WEAPON) return "weapon";
    if (_item.type == ITEM_TYPE.EQUIPMENT) {
        return (_item[$ "equip_type"] == EQUIP_TYPE.ARMOR) ? "armor" : "accessory";
    }
    return undefined;
}

// Retorna true se a classe informada pode usar/equipar o item
function inv_can_class_use(_item, _class_id) {
    if (_item == undefined) return false;
    var _allowed = _item[$ "allowed_classes"];

    // undefined ou array vazio = liberado para todas as classes
    if (_allowed == undefined || !is_array(_allowed) || array_length(_allowed) == 0) {
        return true;
    }
    return array_contains(_allowed, _class_id);
}

// Monta texto com as classes permitidas para tooltips e avisos
function inv_get_classes_label(_item) {
    var _allowed = _item[$ "allowed_classes"];
    if (_allowed == undefined || !is_array(_allowed) || array_length(_allowed) == 0) {
        return "Todas as classes";
    }

    if (!variable_global_exists("classes")) init_classes();
    var _out = "";
    for (var i = 0; i < array_length(_allowed); i++) {
        var _cid  = _allowed[i];
        var _name = (_cid >= 0 && _cid < array_length(global.classes)) ? global.classes[_cid].name : "Classe";
        _out += (i > 0 ? ", " : "") + _name;
    }
    return _out;
}

// Rotulo legivel do tipo para tooltips e menu do inventario
function item_get_type_label(_item) {
    switch (_item.type) {
        case ITEM_TYPE.CONSUMABLE:
            return ((_item[$ "key_type"] ?? KEY_TYPE.NONE) != KEY_TYPE.NONE) ? "Usavel - Chave" : "Usavel";
        case ITEM_TYPE.WEAPON:
            return "Equipavel - Arma";
        case ITEM_TYPE.EQUIPMENT:
            return (_item[$ "equip_type"] == EQUIP_TYPE.ARMOR) ? "Equipavel - Armadura" : "Equipavel - Acessorio";
        case ITEM_TYPE.FILE:
            return "Arquivo";
    }
    return "Item";
}

// Abre caixa de dialogo do FILE e salva o id no historico global
function item_open_file(_hud, _file_item) {
    if (_file_item == undefined || _file_item.type != ITEM_TYPE.FILE) exit;

    _hud.reading_file = _file_item;

    if (!variable_global_exists("files_archive")) global.files_archive = [];
    if (!array_contains(global.files_archive, _file_item.id)) {
        array_push(global.files_archive, _file_item.id);
    }
}

// Equipa arma/armadura/acessorio trocando com o que ja estava no slot
function inv_equip_from_slot(_hud, _slot_idx) {
    var _item = _hud.inv_grid[_slot_idx];
    if (_item == undefined) exit;

    var _key = inv_get_equip_slot_key(_item);
    if (_key == undefined) exit;

    var _p = Obj_Player.stats;

    if (!inv_can_class_use(_item, _p.class_id)) {
        hud_add_toast("Exclusivo para: " + inv_get_classes_label(_item), c_red);
        exit;
    }

    inv_ensure_equipped(_p);

    var _old = _p.equipped[$ _key];
    if (_old != undefined) inv_apply_item_stats(_p, _old, -1);

    _p.equipped[$ _key]      = _item;
    _hud.inv_grid[_slot_idx] = _old;
    inv_apply_item_stats(_p, _item, 1);
}

// Desequipa e devolve ao primeiro espaco livre do inventario
function inv_unequip_slot(_hud, _key) {
    var _p = Obj_Player.stats;
    inv_ensure_equipped(_p);

    var _item = _p.equipped[$ _key];
    if (_item == undefined) exit;

    for (var i = 0; i < array_length(_hud.inv_grid); i++) {
        if (_hud.inv_grid[i] == undefined) {
            inv_apply_item_stats(_p, _item, -1);
            _hud.inv_grid[i]    = _item;
            _p.equipped[$ _key] = undefined;
            return true;
        }
    }
    return false;
}

// Consome pocao fora de combate (ignora chaves)
function inv_use_item_explore(_hud, _slot_idx) {
    var _item = _hud.inv_grid[_slot_idx];
    if (_item == undefined || _item.type != ITEM_TYPE.CONSUMABLE) exit;

    var _hp = _item[$ "hp_rec"] ?? 0;
    var _mp = _item[$ "mp_rec"] ?? 0;
    if (_hp <= 0 && _mp <= 0) exit;

    var _p = Obj_Player.stats;

    if (!inv_can_class_use(_item, _p.class_id)) {
        hud_add_toast("Exclusivo para: " + inv_get_classes_label(_item), c_red);
        exit;
    }

    if (_hp > 0) _p.life = min(_p.life_max, _p.life + _hp);
    if (_mp > 0) _p.mp   = min(_p.mp_max,   _p.mp   + _mp);

    _hud.inv_grid[_slot_idx] = undefined;
}

// Monta resumo dos bonus/efeitos para o tooltip
function inv_get_item_stats_line(_item) {
    var _parts = [];
    if ((_item[$ "attack"]      ?? 0) != 0) array_push(_parts, "+" + string(_item.attack)      + " ATK");
    if ((_item[$ "defense"]     ?? 0) != 0) array_push(_parts, "+" + string(_item.defense)     + " DEF");
    if ((_item[$ "magic"]       ?? 0) != 0) array_push(_parts, "+" + string(_item.magic)       + " MAG");
    if ((_item[$ "crit_chance"] ?? 0) != 0) array_push(_parts, "+" + string(_item.crit_chance) + "% CRIT");
    if ((_item[$ "hp_rec"]      ?? 0) >  0) array_push(_parts, "+" + string(_item.hp_rec)      + " HP");
    if ((_item[$ "mp_rec"]      ?? 0) >  0) array_push(_parts, "+" + string(_item.mp_rec)      + " MP");

    var _out = "";
    for (var i = 0; i < array_length(_parts); i++) {
        _out += (i > 0 ? " | " : "") + _parts[i];
    }
    return _out;
}

// Retorna array de status do item para exibicao vertical com badges
function inv_get_item_stats_list(_item) {
    var _list = [];
    if (_item == undefined) return _list;

    var _fmt = function(_v, _suf) {
        return ((_v > 0) ? "+" : "") + string(_v) + _suf;
    };

    var _atk  = _item[$ "attack"]      ?? 0;
    var _def  = _item[$ "defense"]     ?? 0;
    var _mag  = _item[$ "magic"]       ?? 0;
    var _crit = _item[$ "crit_chance"] ?? 0;
    var _hp   = _item[$ "hp_rec"]      ?? 0;
    var _mp   = _item[$ "mp_rec"]      ?? 0;

    if (_atk  != 0) array_push(_list, { stat: STAT_ICON.ATK,  text: _fmt(_atk,  " Attack") });
    if (_def  != 0) array_push(_list, { stat: STAT_ICON.DEF,  text: _fmt(_def,  " Defesa") });
    if (_mag  != 0) array_push(_list, { stat: STAT_ICON.MAG,  text: _fmt(_mag,  " Magic") });
    if (_crit != 0) array_push(_list, { stat: STAT_ICON.CRIT, text: _fmt(_crit, "% Crit") });
    if (_hp   >  0) array_push(_list, { stat: STAT_ICON.HP,   text: _fmt(_hp,   " Vida") });
    if (_mp   >  0) array_push(_list, { stat: STAT_ICON.MP,   text: _fmt(_mp,   " Mana") });

    return _list;
}