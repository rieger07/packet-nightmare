class_name UpgradePanel
extends PanelContainer

signal upgrade_requested(upgrade_id: String)

const TRACK_LABELS: Array[String] = ["FLOW", "COOL", "ANOM", "TOPO"]
const TRACK_ORDER: Array[Upgrades.UpgradeTrack] = [
	Upgrades.UpgradeTrack.THROUGHPUT,
	Upgrades.UpgradeTrack.COOLING,
	Upgrades.UpgradeTrack.ANOMALIES,
	Upgrades.UpgradeTrack.TOPOLOGY,
]


class UpgradeSlot extends RefCounted:
	var card: PanelContainer = null
	var name_label: Label = null
	var level_label: Label = null
	var desc_label: Label = null
	var buy_button: Button = null
	var upgrade_id: String = ""


var _active_track: Upgrades.UpgradeTrack = Upgrades.UpgradeTrack.THROUGHPUT
var _tab_buttons: Array[Button] = []
var _slots: Array[UpgradeSlot] = []

var _singularity_card: PanelContainer = null
var _singularity_progress: ProgressBar = null
var _singularity_fill_style: StyleBoxFlat = null
var _singularity_status_label: Label = null
var _singularity_button: Button = null
var _singularity_id: String = "system_singularity"

var _card_afford_style: StyleBoxFlat = null
var _card_muted_style: StyleBoxFlat = null
var _card_maxed_style: StyleBoxFlat = null
var _sing_afford_style: StyleBoxFlat = null
var _sing_muted_style: StyleBoxFlat = null

var _btn_afford_style: StyleBoxFlat = null
var _btn_disabled_style: StyleBoxFlat = null
var _btn_maxed_style: StyleBoxFlat = null
var _btn_sing_afford_style: StyleBoxFlat = null

var _tab_active_style: StyleBoxFlat = null
var _tab_inactive_style: StyleBoxFlat = null


func setup(upgrades: Upgrades) -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 1.0
	offset_left = -388.0
	offset_right = -16.0
	offset_top = 16.0
	offset_bottom = -16.0
	mouse_filter = Control.MOUSE_FILTER_STOP

	_init_styles()
	add_theme_stylebox_override("panel", _make_panel_style(Color(0.20, 0.78, 1.0, 0.65), Color(0.045, 0.062, 0.11, 0.92), 14.0))

	var win_def: Upgrades.UpgradeDef = upgrades.get_win_condition_definition()
	if win_def != null:
		_singularity_id = win_def.id

	var root_box: VBoxContainer = VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 8)
	add_child(root_box)

	var header: Label = _make_label("UPGRADE MATRIX", 14, Color(0.45, 0.92, 1.0, 0.96))
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root_box.add_child(header)

	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	root_box.add_child(tab_row)

	for i: int in range(TRACK_ORDER.size()):
		var tab_btn: Button = Button.new()
		tab_btn.text = TRACK_LABELS[i]
		tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_btn.custom_minimum_size = Vector2(0.0, 32.0)
		tab_btn.focus_mode = Control.FOCUS_NONE
		tab_btn.add_theme_font_size_override("font_size", 12)
		tab_btn.pressed.connect(_on_tab_pressed.bind(i))
		tab_row.add_child(tab_btn)
		_tab_buttons.append(tab_btn)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_box.add_child(scroll)

	var cards_box: VBoxContainer = VBoxContainer.new()
	cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards_box.add_theme_constant_override("separation", 8)
	scroll.add_child(cards_box)

	for slot_idx: int in range(10):
		var slot: UpgradeSlot = _create_upgrade_slot(slot_idx)
		cards_box.add_child(slot.card)
		_slots.append(slot)

	_build_singularity_card(root_box)
	_apply_tab_styles()


func sync_from_sim(sim: PacketSim) -> void:
	var available: float = sim.state.total_bytes
	var upg: Upgrades = sim.upgrades

	for i: int in range(TRACK_ORDER.size()):
		var track: Upgrades.UpgradeTrack = TRACK_ORDER[i]
		var tab_btn: Button = _tab_buttons[i]
		var has_afford: bool = upg.has_affordable_in_track(track, available, false)
		tab_btn.text = (TRACK_LABELS[i] + " *") if has_afford else TRACK_LABELS[i]
		var is_active: bool = track == _active_track
		var style: StyleBoxFlat = _tab_active_style if is_active else _tab_inactive_style
		tab_btn.add_theme_stylebox_override("normal", style)
		tab_btn.add_theme_stylebox_override("hover", style)
		tab_btn.add_theme_stylebox_override("pressed", style)
		tab_btn.add_theme_color_override(
			"font_color",
			Color(0.95, 1.0, 1.0, 1.0) if is_active else (Color(0.45, 1.0, 0.80, 1.0) if has_afford else Color(0.62, 0.72, 0.84, 0.85))
		)

	var defs: Array[Upgrades.UpgradeDef] = upg.get_definitions_for_track(_active_track, false)
	for slot_idx: int in range(_slots.size()):
		var slot: UpgradeSlot = _slots[slot_idx]
		if slot_idx >= defs.size():
			slot.card.visible = false
			slot.upgrade_id = ""
			continue

		var def: Upgrades.UpgradeDef = defs[slot_idx]
		slot.card.visible = true
		slot.upgrade_id = def.id
		slot.name_label.text = def.name
		slot.desc_label.text = def.description

		var level: int = upg.get_level(def.id)
		var maxed: bool = upg.is_maxed(def.id)
		var prereq_met: bool = upg.is_prerequisite_met(def.id)
		var can_buy: bool = not sim.state.is_victory and upg.can_purchase(def.id, available)
		var cost: float = upg.get_next_cost(def.id)

		if maxed:
			slot.level_label.text = "MAX"
			slot.level_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.72, 1.0))
			slot.card.add_theme_stylebox_override("panel", _card_maxed_style)
			slot.buy_button.disabled = true
			slot.buy_button.text = "MAXED"
			slot.buy_button.add_theme_stylebox_override("disabled", _btn_maxed_style)
			slot.buy_button.add_theme_color_override("font_disabled_color", Color(0.55, 0.95, 0.75, 0.92))
		elif not prereq_met:
			slot.level_label.text = "LOCKED"
			slot.level_label.add_theme_color_override("font_color", Color(0.68, 0.56, 0.56, 0.9))
			slot.card.add_theme_stylebox_override("panel", _card_muted_style)
			slot.buy_button.disabled = true
			if def.requires_act3 and not upg.is_act3_unlocked():
				slot.buy_button.text = "REQ 50 GB/s"
			elif def.requires_act2 and not upg.is_act2_unlocked():
				slot.buy_button.text = "REQ 1 GB/s"
			elif def.requires_id == "deploy_sandbox":
				slot.buy_button.text = "REQ SANDBOX"
			elif def.requires_id == "deploy_firewall":
				slot.buy_button.text = "REQ FIREWALL"
			elif def.requires_id == "deploy_router_2":
				slot.buy_button.text = "REQ RTR-02"
			else:
				slot.buy_button.text = "LOCKED"
			slot.buy_button.add_theme_stylebox_override("disabled", _btn_disabled_style)
			slot.buy_button.add_theme_color_override("font_disabled_color", Color(0.60, 0.64, 0.72, 0.85))
		else:
			slot.level_label.text = "LV %d/%d" % [level, def.max_level]
			slot.level_label.add_theme_color_override(
				"font_color",
				Color(0.55, 0.95, 1.0, 1.0) if can_buy else Color(0.65, 0.74, 0.86, 0.88)
			)
			slot.card.add_theme_stylebox_override("panel", _card_afford_style if can_buy else _card_muted_style)
			slot.buy_button.disabled = not can_buy
			slot.buy_button.text = "BUY  %s" % _format_bytes(cost)
			slot.buy_button.add_theme_stylebox_override("normal", _btn_afford_style)
			slot.buy_button.add_theme_stylebox_override("hover", _btn_afford_style)
			slot.buy_button.add_theme_stylebox_override("pressed", _btn_afford_style)
			slot.buy_button.add_theme_stylebox_override("disabled", _btn_disabled_style)
			slot.buy_button.add_theme_color_override("font_color", Color(0.95, 1.0, 1.0, 1.0))
			slot.buy_button.add_theme_color_override("font_disabled_color", Color(0.52, 0.58, 0.68, 0.82))

	_sync_singularity_card(sim)


func _sync_singularity_card(sim: PacketSim) -> void:
	var cost: float = sim.upgrades.get_next_cost(_singularity_id)
	var available: float = sim.state.total_bytes
	var ratio: float = clampf(available / maxf(1.0, cost), 0.0, 1.0)
	var can_buy: bool = not sim.state.is_victory and sim.upgrades.can_purchase(_singularity_id, available)
	var done: bool = sim.state.is_victory

	_singularity_progress.value = 100.0 if done else ratio * 100.0
	if done:
		_singularity_card.add_theme_stylebox_override("panel", _sing_afford_style)
		_singularity_status_label.text = "SINGULARITY ACHIEVED"
		_singularity_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35, 1.0))
		_singularity_fill_style.bg_color = Color(1.0, 0.80, 0.25, 1.0)
		_singularity_button.disabled = true
		_singularity_button.text = "TRANSCENDED"
	elif can_buy:
		_singularity_card.add_theme_stylebox_override("panel", _sing_afford_style)
		_singularity_status_label.text = "READY TO TRANSCEND!"
		_singularity_status_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35, 1.0))
		_singularity_fill_style.bg_color = Color(1.0, 0.78, 0.22, 1.0)
		_singularity_button.disabled = false
		_singularity_button.text = "ACTIVATE (%s)" % _format_bytes(cost)
		_singularity_button.add_theme_stylebox_override("normal", _btn_sing_afford_style)
		_singularity_button.add_theme_stylebox_override("hover", _btn_sing_afford_style)
		_singularity_button.add_theme_stylebox_override("pressed", _btn_sing_afford_style)
		_singularity_button.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02, 1.0))
	else:
		_singularity_card.add_theme_stylebox_override("panel", _sing_muted_style)
		_singularity_status_label.text = "%s / %s" % [_format_bytes(available), _format_bytes(cost)]
		_singularity_status_label.add_theme_color_override("font_color", Color(0.88, 0.68, 0.82, 0.9))
		_singularity_fill_style.bg_color = Color(0.75, 0.28, 0.68, 1.0)
		_singularity_button.disabled = true
		_singularity_button.text = "ACTIVATE (%s)" % _format_bytes(cost)
		_singularity_button.add_theme_stylebox_override("disabled", _btn_disabled_style)
		_singularity_button.add_theme_color_override("font_disabled_color", Color(0.62, 0.56, 0.68, 0.85))


func _create_upgrade_slot(slot_idx: int) -> UpgradeSlot:
	var slot: UpgradeSlot = UpgradeSlot.new()
	slot.card = PanelContainer.new()
	slot.card.custom_minimum_size = Vector2(0.0, 96.0)
	slot.card.add_theme_stylebox_override("panel", _card_muted_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	slot.card.add_child(vbox)

	var top_row: HBoxContainer = HBoxContainer.new()
	vbox.add_child(top_row)

	slot.name_label = _make_label("Upgrade", 13, Color(0.95, 0.98, 1.0, 1.0))
	slot.name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(slot.name_label)

	slot.level_label = _make_label("LV 0/1", 11, Color(0.62, 0.85, 0.95, 1.0))
	top_row.add_child(slot.level_label)

	slot.desc_label = _make_label("", 11, Color(0.68, 0.78, 0.90, 0.9))
	slot.desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(slot.desc_label)

	slot.buy_button = Button.new()
	slot.buy_button.custom_minimum_size = Vector2(0.0, 28.0)
	slot.buy_button.focus_mode = Control.FOCUS_NONE
	slot.buy_button.add_theme_font_size_override("font_size", 12)
	slot.buy_button.pressed.connect(_on_slot_pressed.bind(slot_idx))
	vbox.add_child(slot.buy_button)
	return slot


func _build_singularity_card(parent_box: VBoxContainer) -> void:
	_singularity_card = PanelContainer.new()
	_singularity_card.custom_minimum_size = Vector2(0.0, 118.0)
	_singularity_card.add_theme_stylebox_override("panel", _sing_muted_style)
	parent_box.add_child(_singularity_card)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	_singularity_card.add_child(vbox)

	var title_lbl: Label = _make_label("SYSTEM SINGULARITY", 13, Color(1.0, 0.84, 0.35, 1.0))
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_lbl)

	_singularity_status_label = _make_label("0 B / 12,000 B", 11, Color(0.88, 0.72, 0.86, 0.9))
	_singularity_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_singularity_status_label)

	_singularity_progress = ProgressBar.new()
	_singularity_progress.min_value = 0.0
	_singularity_progress.max_value = 100.0
	_singularity_progress.value = 0.0
	_singularity_progress.show_percentage = false
	_singularity_progress.custom_minimum_size = Vector2(0.0, 10.0)
	_singularity_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0.10, 0.08, 0.14, 0.95)
	bg.set_corner_radius_all(4)
	_singularity_progress.add_theme_stylebox_override("background", bg)

	_singularity_fill_style = StyleBoxFlat.new()
	_singularity_fill_style.bg_color = Color(0.75, 0.28, 0.68, 1.0)
	_singularity_fill_style.set_corner_radius_all(4)
	_singularity_progress.add_theme_stylebox_override("fill", _singularity_fill_style)
	vbox.add_child(_singularity_progress)

	_singularity_button = Button.new()
	_singularity_button.custom_minimum_size = Vector2(0.0, 32.0)
	_singularity_button.focus_mode = Control.FOCUS_NONE
	_singularity_button.add_theme_font_size_override("font_size", 12)
	_singularity_button.pressed.connect(_on_singularity_pressed)
	vbox.add_child(_singularity_button)


func _on_tab_pressed(index: int) -> void:
	if index < 0 or index >= TRACK_ORDER.size():
		return
	_active_track = TRACK_ORDER[index]
	_apply_tab_styles()


func _on_slot_pressed(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= _slots.size():
		return
	var target_id: String = _slots[slot_idx].upgrade_id
	if not target_id.is_empty():
		upgrade_requested.emit(target_id)


func _on_singularity_pressed() -> void:
	upgrade_requested.emit(_singularity_id)


func _apply_tab_styles() -> void:
	for i: int in range(_tab_buttons.size()):
		var is_active: bool = TRACK_ORDER[i] == _active_track
		var style: StyleBoxFlat = _tab_active_style if is_active else _tab_inactive_style
		_tab_buttons[i].add_theme_stylebox_override("normal", style)
		_tab_buttons[i].add_theme_stylebox_override("hover", style)
		_tab_buttons[i].add_theme_stylebox_override("pressed", style)


func _init_styles() -> void:
	_card_afford_style = _make_panel_style(Color(0.24, 0.95, 0.85, 0.92), Color(0.075, 0.12, 0.18, 0.95), 10.0)
	_card_muted_style = _make_panel_style(Color(0.20, 0.27, 0.38, 0.72), Color(0.058, 0.076, 0.125, 0.90), 10.0)
	_card_maxed_style = _make_panel_style(Color(0.25, 0.78, 0.50, 0.78), Color(0.055, 0.11, 0.095, 0.92), 10.0)

	_sing_afford_style = _make_panel_style(Color(1.0, 0.82, 0.25, 1.0), Color(0.14, 0.08, 0.16, 0.96), 10.0)
	_sing_muted_style = _make_panel_style(Color(0.68, 0.28, 0.62, 0.75), Color(0.08, 0.06, 0.12, 0.94), 10.0)

	_btn_afford_style = _make_panel_style(Color(0.28, 1.0, 0.88, 1.0), Color(0.09, 0.32, 0.38, 0.98), 4.0)
	_btn_disabled_style = _make_panel_style(Color(0.22, 0.26, 0.34, 0.65), Color(0.08, 0.10, 0.15, 0.92), 4.0)
	_btn_maxed_style = _make_panel_style(Color(0.28, 0.72, 0.48, 0.75), Color(0.08, 0.20, 0.14, 0.92), 4.0)
	_btn_sing_afford_style = _make_panel_style(Color(1.0, 0.95, 0.55, 1.0), Color(0.95, 0.72, 0.18, 1.0), 4.0)

	_tab_active_style = _make_panel_style(Color(0.30, 0.96, 1.0, 0.98), Color(0.10, 0.24, 0.36, 0.98), 4.0)
	_tab_inactive_style = _make_panel_style(Color(0.20, 0.30, 0.44, 0.65), Color(0.06, 0.09, 0.15, 0.90), 4.0)


func _make_panel_style(border_color: Color, bg_color: Color, margin: float) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(7)
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _format_bytes(value: float) -> String:
	if value >= 1.0e12:
		return "%.2f TB" % (value / 1.0e12)
	if value >= 1.0e9:
		return "%.2f GB" % (value / 1.0e9)
	if value >= 1.0e6:
		return "%.2f MB" % (value / 1.0e6)
	if value >= 1.0e3:
		return "%.2f KB" % (value / 1.0e3)
	return "%d B" % int(round(value))
