class_name IntroModal
extends Control

signal start_requested()


class RuleCard extends RefCounted:
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null
	var heading_label: Label = null
	var body_label: Label = null


var _panel_style: StyleBoxFlat = null
var _title_label: Label = null
var _subtitle_label: Label = null
var _cards: Array[RuleCard] = []
var _action_button: Button = null
var _button_style: StyleBoxFlat = null


func setup() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 60

	var dim: ColorRect = ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.02, 0.04, 0.84)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(560.0, 390.0)
	_panel_style = StyleBoxFlat.new()
	_panel_style.bg_color = Color(0.05, 0.068, 0.125, 0.98)
	_panel_style.border_color = Color(0.28, 0.92, 1.0, 0.95)
	_panel_style.set_border_width_all(3)
	_panel_style.set_corner_radius_all(12)
	_panel_style.content_margin_left = 28.0
	_panel_style.content_margin_right = 28.0
	_panel_style.content_margin_top = 24.0
	_panel_style.content_margin_bottom = 24.0
	panel.add_theme_stylebox_override("panel", _panel_style)
	center.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	_title_label = _make_label("PACKET NIGHTMARE", 28, Color(0.45, 0.95, 1.0, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(_title_label)

	_subtitle_label = _make_label(
		"Scale network bandwidth from B/s to System Singularity.",
		13,
		Color(0.76, 0.86, 0.98, 0.92),
		HORIZONTAL_ALIGNMENT_CENTER
	)
	vbox.add_child(_subtitle_label)

	_cards.clear()
	for _i: int in range(3):
		var rc: RuleCard = _create_rule_card()
		vbox.add_child(rc.panel)
		_cards.append(rc)

	_action_button = Button.new()
	_action_button.text = "INITIALIZE NETWORK"
	_action_button.custom_minimum_size = Vector2(240.0, 44.0)
	_action_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_action_button.focus_mode = Control.FOCUS_NONE
	_action_button.add_theme_font_size_override("font_size", 15)
	_button_style = StyleBoxFlat.new()
	_button_style.bg_color = Color(0.16, 0.72, 0.86, 1.0)
	_button_style.border_color = Color(0.62, 0.98, 1.0, 1.0)
	_button_style.set_border_width_all(2)
	_button_style.set_corner_radius_all(8)
	_action_button.add_theme_stylebox_override("normal", _button_style)
	_action_button.add_theme_stylebox_override("hover", _button_style)
	_action_button.add_theme_stylebox_override("pressed", _button_style)
	_action_button.add_theme_color_override("font_color", Color(0.03, 0.06, 0.10, 1.0))
	_action_button.pressed.connect(_on_start_pressed)
	vbox.add_child(_action_button)

	show_act(1)
	visible = false


func show_modal() -> void:
	show_act(1)


func show_act(act: int) -> void:
	match act:
		2:
			_apply_theme(
				Color(1.0, 0.28, 0.30, 0.96),
				Color(0.86, 0.22, 0.26, 1.0),
				Color(1.0, 0.62, 0.60, 1.0)
			)
			_title_label.text = "ACT 2: VIRUS OUTBREAK"
			_title_label.add_theme_color_override("font_color", Color(1.0, 0.38, 0.36, 1.0))
			_subtitle_label.text = "1 GB/s reached. External threats are entering your network."
			_action_button.text = "ENGAGE DEFENSES"
			_set_card(0, "RED CORRUPTED PACKETS", "Click red spiky packets on the wire to purge them before they reach SINK-01.", Color(1.0, 0.32, 0.34, 1.0))
			_set_card(1, "DDOS THROTTLE (-50%)", "If a virus hits SINK-01, network throughput drops by 50% for 5 seconds.", Color(1.0, 0.62, 0.24, 1.0))
			_set_card(2, "FIREWALL & RECLAMATION", "Unlock FW-01 in TOPO to auto-purge viruses (hover to vent), then reclaim 10x payload.", Color(0.32, 0.95, 0.85, 1.0))
		3:
			_apply_theme(
				Color(0.80, 0.38, 1.0, 0.96),
				Color(0.62, 0.26, 0.92, 1.0),
				Color(0.90, 0.72, 1.0, 1.0)
			)
			_title_label.text = "ACT 3: ROGUE AI AGENTS"
			_title_label.add_theme_color_override("font_color", Color(0.86, 0.52, 1.0, 1.0))
			_subtitle_label.text = "50 GB/s reached. Autonomous agents are attacking your nodes."
			_action_button.text = "COUNTERATTACK"
			_set_card(0, "NODE HIJACKS", "Agents latch onto a Router or Firewall (-35% speed, +heat). Click hijacked nodes 3x to evict.", Color(0.88, 0.42, 1.0, 1.0))
			_set_card(1, "AI SWARM WAVES", "Watch for the 3s warning before fast virus floods hit. Vent FW-01 and click stragglers.", Color(1.0, 0.32, 0.34, 1.0))
			_set_card(2, "SANDBOX, CAPACITOR & BOUNTY", "Deploy SBX-01 to trap Agents, Thermal Capacitor to dump heat, and earn swarm bounties.", Color(1.0, 0.82, 0.30, 1.0))
		_:
			_apply_theme(
				Color(0.28, 0.92, 1.0, 0.95),
				Color(0.16, 0.72, 0.86, 1.0),
				Color(0.62, 0.98, 1.0, 1.0)
			)
			_title_label.text = "PACKET NIGHTMARE"
			_title_label.add_theme_color_override("font_color", Color(0.45, 0.95, 1.0, 1.0))
			_subtitle_label.text = "Scale network bandwidth from B/s to System Singularity."
			_action_button.text = "INITIALIZE NETWORK"
			_set_card(0, "HOVER TO VENT", "Hover hot Routers or Coolers to vent heat and avoid thermal throttling.", Color(0.28, 0.95, 0.90, 1.0))
			_set_card(1, "CLICK ANOMALIES", "Click glowing Anomaly packets for burst bytes. Automate them with ANOM upgrades.", Color(1.0, 0.82, 0.28, 1.0))
			_set_card(2, "EXPAND TOPOLOGY", "Buy FLOW, COOL, and TOPO upgrades to scale your network toward Singularity.", Color(0.42, 0.76, 1.0, 1.0))
	visible = true


func hide_modal() -> void:
	visible = false


func _on_start_pressed() -> void:
	start_requested.emit()


func _apply_theme(panel_border: Color, btn_bg: Color, btn_border: Color) -> void:
	if _panel_style != null:
		_panel_style.border_color = panel_border
	if _button_style != null:
		_button_style.bg_color = btn_bg
		_button_style.border_color = btn_border


func _set_card(idx: int, heading: String, body: String, accent: Color) -> void:
	if idx < 0 or idx >= _cards.size():
		return
	var rc: RuleCard = _cards[idx]
	rc.style.border_color = Color(accent.r, accent.g, accent.b, 0.78)
	rc.heading_label.text = heading
	rc.heading_label.add_theme_color_override("font_color", accent)
	rc.body_label.text = body


func _create_rule_card() -> RuleCard:
	var rc: RuleCard = RuleCard.new()
	rc.panel = PanelContainer.new()
	rc.style = StyleBoxFlat.new()
	rc.style.bg_color = Color(0.075, 0.095, 0.165, 0.92)
	rc.style.border_color = Color(0.28, 0.92, 1.0, 0.75)
	rc.style.set_border_width_all(1)
	rc.style.border_width_left = 4
	rc.style.set_corner_radius_all(6)
	rc.style.content_margin_left = 12.0
	rc.style.content_margin_right = 12.0
	rc.style.content_margin_top = 8.0
	rc.style.content_margin_bottom = 8.0
	rc.panel.add_theme_stylebox_override("panel", rc.style)

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	rc.panel.add_child(box)

	rc.heading_label = _make_label("", 12, Color(0.45, 0.95, 1.0, 1.0), HORIZONTAL_ALIGNMENT_LEFT)
	box.add_child(rc.heading_label)

	rc.body_label = _make_label("", 11, Color(0.84, 0.90, 0.98, 0.92), HORIZONTAL_ALIGNMENT_LEFT)
	rc.body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(rc.body_label)
	return rc


func _make_label(text: String, font_size: int, color: Color, align: HorizontalAlignment) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.horizontal_alignment = align
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl
