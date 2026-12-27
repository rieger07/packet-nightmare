extends Node2D

const SAVE_PATH: String = "user://save.json"
const AUTOSAVE_INTERVAL: float = 10.0
const RESET_CONFIRM_TIMEOUT: float = 3.5
const MAX_POPUP_POOL: int = 20
const MAX_SINK_POPUPS: int = 6
const MAX_PARTICLE_BURSTS: int = 12
const MAX_SHAKE_OFFSET: float = 11.0
const SHAKE_DECAY_RATE: float = 2.6


class GridBackdrop extends Node2D:
	func _draw() -> void:
		var w: float = 1280.0
		var h: float = 720.0
		draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.0352941, 0.0431373, 0.0705882, 1.0), true)

		var step: float = 40.0
		var minor_col: Color = Color(0.08, 0.13, 0.22, 0.38)
		var major_col: Color = Color(0.11, 0.20, 0.34, 0.55)

		var x: float = 0.0
		while x <= w:
			var is_major_x: bool = int(round(x)) % 160 == 0
			draw_line(Vector2(x, 0.0), Vector2(x, h), major_col if is_major_x else minor_col, 1.0)
			x += step

		var y: float = 0.0
		while y <= h:
			var is_major_y: bool = int(round(y)) % 160 == 0
			draw_line(Vector2(0.0, y), Vector2(w, y), major_col if is_major_y else minor_col, 1.0)
			y += step


class PulseRing extends Node2D:
	var color: Color = Color(0.35, 1.5, 1.8, 1.0)
	var radius: float = 12.0
	var max_radius: float = 72.0
	var life: float = 0.45
	var elapsed: float = 0.0

	func _process(delta: float) -> void:
		elapsed += delta
		if elapsed >= life:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		var t: float = clampf(elapsed / life, 0.0, 1.0)
		var current_r: float = lerpf(radius, max_radius, t)
		var alpha: float = (1.0 - t) * 0.9
		var col: Color = Color(color.r, color.g, color.b, alpha)
		draw_arc(Vector2.ZERO, current_r, 0.0, TAU, 36, col, 3.0 * (1.0 - t * 0.5), true)


class FloatingPopup extends Node2D:
	var life: float = 0.95
	var elapsed: float = 0.0
	var velocity: Vector2 = Vector2(0.0, -48.0)
	var label: Label = null
	var active: bool = false
	var is_sink_popup: bool = false
	var spawn_seq: int = 0

	func init_pool_slot() -> void:
		label = Label.new()
		label.position = Vector2(-110.0, -14.0)
		label.size = Vector2(220.0, 28.0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
		visible = false
		active = false

	func activate(
		text: String,
		start_pos: Vector2,
		color: Color,
		font_size: int,
		sink_popup: bool,
		seq: int
	) -> void:
		position = start_pos
		elapsed = 0.0
		life = 0.80 if sink_popup else 0.95
		velocity = Vector2(0.0, -42.0 if sink_popup else -50.0)
		is_sink_popup = sink_popup
		spawn_seq = seq
		modulate.a = 1.0
		label.text = text
		label.add_theme_font_size_override("font_size", font_size)
		label.add_theme_color_override("font_color", color)
		active = true
		visible = true

	func deactivate() -> void:
		active = false
		visible = false

	func _process(delta: float) -> void:
		if not active:
			return
		elapsed += delta
		if elapsed >= life:
			deactivate()
			return
		position += velocity * delta
		var t: float = clampf(elapsed / life, 0.0, 1.0)
		modulate.a = 1.0 - t * t


var _sim: PacketSim = null
var _sfx: SfxManager = null
var _camera: Camera2D = null

var _edges_root: Node2D = null
var _packets_root: Node2D = null
var _nodes_root: Node2D = null
var _effects_root: Node2D = null
var _particles_root: Node2D = null
var _popups_root: Node2D = null

var _edge_views: Dictionary = {}
var _node_views: Dictionary = {}
var _packet_views: Dictionary = {}
var _popup_pool: Array[FloatingPopup] = []
var _popup_seq: int = 0
var _particle_pool: Array[GPUParticles2D] = []
var _particle_index: int = 0

var _shake_trauma: float = 0.0
var _shake_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _autosave_timer: float = 0.0
var _reset_confirm_timer: float = 0.0

var _bytes_label: Label = null
var _bps_label: Label = null
var _anomalies_label: Label = null
var _time_label: Label = null
var _heat_title_label: Label = null
var _heat_value_label: Label = null
var _heat_status_label: Label = null
var _heat_bar: ProgressBar = null
var _heat_fill_style: StyleBoxFlat = null
var _hint_label: Label = null
var _act2_banner: PanelContainer = null
var _act2_banner_label: Label = null
var _act2_banner_timer: float = 0.0
var _ddos_badge: PanelContainer = null
var _ddos_badge_label: Label = null
var _mute_button: Button = null
var _reset_save_button: Button = null
var _reset_normal_style: StyleBoxFlat = null
var _reset_confirm_style: StyleBoxFlat = null
var _upgrade_panel: UpgradePanel = null
var _victory_modal: VictoryModal = null
var _intro_modal: IntroModal = null
var _is_intro_open: bool = false
var _music_unlocked: bool = false
var _mixer_panel: PanelContainer = null
var _mixer_act_label: Label = null
var _master_mute_button: Button = null
var _music_slider: HSlider = null
var _music_value_label: Label = null
var _music_mute_button: Button = null
var _sfx_slider: HSlider = null
var _sfx_value_label: Label = null
var _sfx_mute_button: Button = null
var _mixer_on_style: StyleBoxFlat = null
var _mixer_off_style: StyleBoxFlat = null


func _ready() -> void:
	_shake_rng.randomize()
	_camera = get_node_or_null("Camera2D") as Camera2D
	_sim = PacketSim.new()
	_sim.setup_milestone_1_graph()
	_sfx = SfxManager.new()
	_sfx.name = "SfxManager"
	add_child(_sfx)

	var loaded: bool = _load_game()

	_build_layers()
	_build_pools()
	_build_graph_views()
	_build_hud()
	_sync_music_act()
	if _sim.state.is_victory and _victory_modal != null:
		_victory_modal.show_summary(_sim.state)
	elif not loaded and _intro_modal != null:
		_show_act_tutorial(1)
	_sync_views(0.0)


func _unhandled_input(event: InputEvent) -> void:
	if _sim == null or _sim.state.is_victory or _is_intro_open:
		return
	if event is InputEventMouseMotion:
		_sim.set_pointer_position(get_global_mouse_position())
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_unlock_music()
			var world_pos: Vector2 = get_global_mouse_position()
			_sim.try_click_at(world_pos)
	elif event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed:
			_unlock_music()


func _process(delta: float) -> void:
	if _sim == null:
		return
	if not _is_intro_open:
		_sim.step(delta)
		_handle_sim_events()
		_autosave_timer += delta
		if _autosave_timer >= AUTOSAVE_INTERVAL:
			_autosave_timer = 0.0
			_save_game()
	_update_screen_shake(delta)
	_update_reset_confirm_timer(delta)
	_sync_views(delta)


func _build_layers() -> void:
	var backdrop: GridBackdrop = GridBackdrop.new()
	backdrop.z_index = -10
	add_child(backdrop)

	_edges_root = Node2D.new()
	_edges_root.name = "Edges"
	add_child(_edges_root)

	_packets_root = Node2D.new()
	_packets_root.name = "Packets"
	add_child(_packets_root)

	_nodes_root = Node2D.new()
	_nodes_root.name = "Nodes"
	add_child(_nodes_root)

	_effects_root = Node2D.new()
	_effects_root.name = "Effects"
	_effects_root.z_index = 10
	add_child(_effects_root)

	_particles_root = Node2D.new()
	_particles_root.name = "Particles"
	_particles_root.z_index = 11
	add_child(_particles_root)

	_popups_root = Node2D.new()
	_popups_root.name = "Popups"
	_popups_root.z_index = 12
	add_child(_popups_root)


func _build_pools() -> void:
	_popup_pool.clear()
	for i: int in range(MAX_POPUP_POOL):
		var popup: FloatingPopup = FloatingPopup.new()
		popup.init_pool_slot()
		_popups_root.add_child(popup)
		_popup_pool.append(popup)

	_particle_pool.clear()
	for i: int in range(MAX_PARTICLE_BURSTS):
		var burst: GPUParticles2D = GPUParticles2D.new()
		burst.amount = 18
		burst.lifetime = 0.55
		burst.one_shot = true
		burst.explosiveness = 0.92
		burst.emitting = false

		var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
		mat.direction = Vector3(0.0, -1.0, 0.0)
		mat.spread = 180.0
		mat.gravity = Vector3.ZERO
		mat.initial_velocity_min = 70.0
		mat.initial_velocity_max = 180.0
		mat.scale_min = 2.5
		mat.scale_max = 5.0
		mat.color = Color(2.0, 1.5, 0.35, 1.0)
		burst.process_material = mat
		_particles_root.add_child(burst)
		_particle_pool.append(burst)


func _build_graph_views() -> void:
	for edge_data: GraphState.GraphEdgeData in _sim.state.edges:
		_ensure_edge_view(edge_data)
	for node_data: GraphState.GraphNodeData in _sim.state.nodes:
		_ensure_node_view(node_data)


func _ensure_edge_view(edge_data: GraphState.GraphEdgeData) -> void:
	if _edge_views.has(edge_data.id):
		return
	var from_node: GraphState.GraphNodeData = _sim.state.get_node(edge_data.from_node_id)
	var to_node: GraphState.GraphNodeData = _sim.state.get_node(edge_data.to_node_id)
	if from_node == null or to_node == null:
		return
	var ev: EdgeView = EdgeView.new()
	ev.setup(edge_data, from_node.position, to_node.position)
	_edges_root.add_child(ev)
	_edge_views[edge_data.id] = ev


func _ensure_node_view(node_data: GraphState.GraphNodeData) -> void:
	if _node_views.has(node_data.id):
		return
	var nv: NodeView = NodeView.new()
	nv.setup(node_data)
	_nodes_root.add_child(nv)
	_node_views[node_data.id] = nv


func _clear_dynamic_views() -> void:
	for child: Node in _edges_root.get_children():
		child.queue_free()
	for child: Node in _packets_root.get_children():
		child.queue_free()
	for child: Node in _nodes_root.get_children():
		child.queue_free()
	for child: Node in _effects_root.get_children():
		child.queue_free()
	for popup: FloatingPopup in _popup_pool:
		popup.deactivate()
	for burst: GPUParticles2D in _particle_pool:
		burst.emitting = false
	_edge_views.clear()
	_packet_views.clear()
	_node_views.clear()


func _build_hud() -> void:
	var hud_layer: CanvasLayer = CanvasLayer.new()
	hud_layer.name = "HUD"
	add_child(hud_layer)

	var root_ctrl: Control = Control.new()
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(root_ctrl)

	# Top-left stats panel (left playfield x = 20..290)
	var stats_panel: PanelContainer = PanelContainer.new()
	stats_panel.position = Vector2(20.0, 16.0)
	stats_panel.custom_minimum_size = Vector2(270.0, 118.0)
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.20, 0.90, 1.0, 0.72)))
	root_ctrl.add_child(stats_panel)

	var stats_box: VBoxContainer = VBoxContainer.new()
	stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_box.add_theme_constant_override("separation", 4)
	stats_panel.add_child(stats_box)

	var title_lbl: Label = _make_hud_label("PACKET NIGHTMARE", 12, Color(0.42, 0.92, 1.0, 0.92))
	stats_box.add_child(title_lbl)

	_bytes_label = _make_hud_label("BYTES: 0 B", 21, Color(0.95, 0.98, 1.0, 1.0))
	stats_box.add_child(_bytes_label)

	_bps_label = _make_hud_label("RATE: 0.0 B/s", 13, Color(0.48, 1.0, 0.76, 1.0))
	stats_box.add_child(_bps_label)

	_anomalies_label = _make_hud_label("ANOMALIES: 0", 12, Color(1.0, 0.78, 0.30, 1.0))
	stats_box.add_child(_anomalies_label)

	_time_label = _make_hud_label("TIME: 00:00", 12, Color(0.68, 0.80, 0.94, 0.9))
	stats_box.add_child(_time_label)

	# Top-right-of-graph thermal panel (left playfield x = 602..872)
	var heat_panel: PanelContainer = PanelContainer.new()
	heat_panel.position = Vector2(602.0, 16.0)
	heat_panel.custom_minimum_size = Vector2(270.0, 110.0)
	heat_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heat_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.24, 0.95, 0.85, 0.72)))
	root_ctrl.add_child(heat_panel)

	var heat_box: VBoxContainer = VBoxContainer.new()
	heat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heat_box.add_theme_constant_override("separation", 5)
	heat_panel.add_child(heat_box)

	_heat_title_label = _make_hud_label("RTR-01 THERMAL", 12, Color(0.55, 0.88, 0.92, 0.9))
	heat_box.add_child(_heat_title_label)

	_heat_value_label = _make_hud_label("0%", 21, Color(0.95, 0.98, 1.0, 1.0))
	heat_box.add_child(_heat_value_label)

	_heat_bar = ProgressBar.new()
	_heat_bar.min_value = 0.0
	_heat_bar.max_value = 100.0
	_heat_bar.value = 0.0
	_heat_bar.show_percentage = false
	_heat_bar.custom_minimum_size = Vector2(220.0, 14.0)
	_heat_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bar_bg: StyleBoxFlat = StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.08, 0.11, 0.18, 0.95)
	bar_bg.set_corner_radius_all(4)
	_heat_bar.add_theme_stylebox_override("background", bar_bg)

	_heat_fill_style = StyleBoxFlat.new()
	_heat_fill_style.bg_color = Color(0.22, 0.95, 0.88, 1.0)
	_heat_fill_style.set_corner_radius_all(4)
	_heat_bar.add_theme_stylebox_override("fill", _heat_fill_style)
	heat_box.add_child(_heat_bar)

	_heat_status_label = _make_hud_label("NOMINAL", 12, Color(0.38, 0.95, 0.88, 1.0))
	heat_box.add_child(_heat_status_label)

	# Bottom hint banner centered under graph (x = 120..760)
	var hint_panel: PanelContainer = PanelContainer.new()
	hint_panel.position = Vector2(120.0, 668.0)
	hint_panel.custom_minimum_size = Vector2(640.0, 36.0)
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.22, 0.45, 0.72, 0.55)))
	root_ctrl.add_child(hint_panel)

	_hint_label = _make_hud_label(
		"HOVER ROUTER/COOLER TO VENT  •  CLICK ANOMALIES FOR BURST",
		12,
		Color(0.76, 0.88, 1.0, 0.95)
	)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_panel.add_child(_hint_label)

	# Persistent Act 2 alert banner (fades cleanly after 8.5s)
	_act2_banner = PanelContainer.new()
	_act2_banner.position = Vector2(90.0, 130.0)
	_act2_banner.custom_minimum_size = Vector2(700.0, 42.0)
	_act2_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_act2_banner.visible = false
	var act2_style: StyleBoxFlat = _make_panel_style(Color(1.0, 0.24, 0.28, 0.96))
	act2_style.bg_color = Color(0.18, 0.04, 0.06, 0.95)
	_act2_banner.add_theme_stylebox_override("panel", act2_style)
	root_ctrl.add_child(_act2_banner)

	_act2_banner_label = _make_hud_label(
		"ACT 2 UNLOCKED: RED VIRUSES INBOUND — CLICK TO PURGE OR DEPLOY FIREWALL (TOPO)",
		13,
		Color(1.0, 0.42, 0.36, 1.0)
	)
	_act2_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_act2_banner.add_child(_act2_banner_label)

	# DDoS active throttle badge under top-left stats panel
	_ddos_badge = PanelContainer.new()
	_ddos_badge.position = Vector2(20.0, 140.0)
	_ddos_badge.custom_minimum_size = Vector2(270.0, 32.0)
	_ddos_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ddos_badge.visible = false
	var ddos_style: StyleBoxFlat = _make_panel_style(Color(1.0, 0.22, 0.26, 0.96))
	ddos_style.bg_color = Color(0.22, 0.04, 0.06, 0.94)
	ddos_style.content_margin_top = 4.0
	ddos_style.content_margin_bottom = 4.0
	_ddos_badge.add_theme_stylebox_override("panel", ddos_style)
	root_ctrl.add_child(_ddos_badge)

	_ddos_badge_label = _make_hud_label("DDOS THROTTLE -50% (5.0s)", 12, Color(1.0, 0.42, 0.36, 1.0))
	_ddos_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ddos_badge.add_child(_ddos_badge_label)

	# Compact utility controls (Mute & 2-click Reset Save) in top gap
	var util_row: HBoxContainer = HBoxContainer.new()
	util_row.position = Vector2(330.0, 16.0)
	util_row.add_theme_constant_override("separation", 8)
	root_ctrl.add_child(util_row)

	_mute_button = Button.new()
	_mute_button.custom_minimum_size = Vector2(106.0, 32.0)
	_mute_button.focus_mode = Control.FOCUS_NONE
	_mute_button.add_theme_font_size_override("font_size", 12)
	var mute_style: StyleBoxFlat = _make_panel_style(Color(0.28, 0.85, 1.0, 0.80))
	mute_style.content_margin_top = 4.0
	mute_style.content_margin_bottom = 4.0
	mute_style.content_margin_left = 10.0
	mute_style.content_margin_right = 10.0
	_mute_button.add_theme_stylebox_override("normal", mute_style)
	_mute_button.add_theme_stylebox_override("hover", mute_style)
	_mute_button.add_theme_stylebox_override("pressed", mute_style)
	_mute_button.add_theme_color_override("font_color", Color(0.88, 0.96, 1.0, 1.0))
	_mute_button.pressed.connect(_on_mute_pressed)
	util_row.add_child(_mute_button)
	_sync_mute_button()

	_reset_normal_style = _make_panel_style(Color(0.55, 0.62, 0.78, 0.72))
	_reset_normal_style.content_margin_top = 4.0
	_reset_normal_style.content_margin_bottom = 4.0
	_reset_normal_style.content_margin_left = 10.0
	_reset_normal_style.content_margin_right = 10.0
	_reset_confirm_style = _make_panel_style(Color(1.0, 0.28, 0.30, 0.98))
	_reset_confirm_style.bg_color = Color(0.28, 0.06, 0.08, 0.96)
	_reset_confirm_style.content_margin_top = 4.0
	_reset_confirm_style.content_margin_bottom = 4.0
	_reset_confirm_style.content_margin_left = 10.0
	_reset_confirm_style.content_margin_right = 10.0

	_reset_save_button = Button.new()
	_reset_save_button.text = "Reset?"
	_reset_save_button.custom_minimum_size = Vector2(98.0, 32.0)
	_reset_save_button.focus_mode = Control.FOCUS_NONE
	_reset_save_button.add_theme_font_size_override("font_size", 12)
	_reset_save_button.add_theme_stylebox_override("normal", _reset_normal_style)
	_reset_save_button.add_theme_stylebox_override("hover", _reset_normal_style)
	_reset_save_button.add_theme_stylebox_override("pressed", _reset_normal_style)
	_reset_save_button.add_theme_color_override("font_color", Color(0.84, 0.88, 0.96, 1.0))
	_reset_save_button.pressed.connect(_on_reset_save_pressed)
	util_row.add_child(_reset_save_button)

	_build_mixer_panel(root_ctrl)

	# Right-side Upgrade Panel
	_upgrade_panel = UpgradePanel.new()
	_upgrade_panel.setup(_sim.upgrades)
	_upgrade_panel.upgrade_requested.connect(_on_upgrade_requested)
	_upgrade_panel.mouse_entered.connect(_on_upgrade_panel_mouse_entered)
	root_ctrl.add_child(_upgrade_panel)

	# Full-screen Victory Modal
	_victory_modal = VictoryModal.new()
	_victory_modal.setup()
	_victory_modal.reset_requested.connect(_on_reset_requested)
	root_ctrl.add_child(_victory_modal)

	# Full-screen Startup Intro Modal
	_intro_modal = IntroModal.new()
	_intro_modal.setup()
	_intro_modal.start_requested.connect(_on_intro_start_requested)
	root_ctrl.add_child(_intro_modal)


func _show_act_tutorial(act: int) -> void:
	if _intro_modal == null:
		return
	_is_intro_open = true
	if _sim != null:
		_sim.clear_hover()
	_intro_modal.show_act(act)


func _on_intro_start_requested() -> void:
	_is_intro_open = false
	if _intro_modal != null:
		_intro_modal.hide_modal()
	_unlock_music()


func _on_upgrade_requested(upgrade_id: String) -> void:
	if _sim == null:
		return
	_unlock_music()
	if _sim.try_purchase_upgrade(upgrade_id):
		_save_game()


func _unlock_music() -> void:
	_music_unlocked = true
	if _sfx != null:
		_sync_music_act()
		_sfx.ensure_music_started()


func _sync_music_act() -> void:
	if _sfx == null or _sim == null:
		return
	var target_act: int = 1
	if _sim.state.is_victory:
		target_act = SfxManager.MUSIC_ACT_SINGULARITY
	elif _sim.state.act3_unlocked:
		target_act = 3
	elif _sim.state.act2_unlocked:
		target_act = 2
	_sfx.set_music_act(target_act, _music_unlocked)
	_sync_mixer_ui()


func _on_mute_pressed() -> void:
	_unlock_music()
	if _mixer_panel != null:
		_mixer_panel.visible = not _mixer_panel.visible
		_sync_mixer_ui()


func _sync_mute_button() -> void:
	if _mute_button == null or _sfx == null:
		return
	_mute_button.text = "AUDIO (M)" if _sfx.is_muted() else "AUDIO"


func _build_mixer_panel(parent_ctrl: Control) -> void:
	_mixer_on_style = _make_panel_style(Color(0.28, 0.90, 0.85, 0.90))
	_mixer_on_style.bg_color = Color(0.08, 0.24, 0.28, 0.96)
	_mixer_on_style.content_margin_top = 3.0
	_mixer_on_style.content_margin_bottom = 3.0
	_mixer_on_style.content_margin_left = 8.0
	_mixer_on_style.content_margin_right = 8.0

	_mixer_off_style = _make_panel_style(Color(0.95, 0.30, 0.34, 0.90))
	_mixer_off_style.bg_color = Color(0.24, 0.06, 0.08, 0.96)
	_mixer_off_style.content_margin_top = 3.0
	_mixer_off_style.content_margin_bottom = 3.0
	_mixer_off_style.content_margin_left = 8.0
	_mixer_off_style.content_margin_right = 8.0

	_mixer_panel = PanelContainer.new()
	_mixer_panel.position = Vector2(316.0, 54.0)
	_mixer_panel.custom_minimum_size = Vector2(268.0, 152.0)
	_mixer_panel.visible = false
	_mixer_panel.z_index = 40
	_mixer_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel_sb: StyleBoxFlat = _make_panel_style(Color(0.28, 0.88, 1.0, 0.92))
	panel_sb.bg_color = Color(0.045, 0.065, 0.125, 0.97)
	_mixer_panel.add_theme_stylebox_override("panel", panel_sb)
	_mixer_panel.mouse_entered.connect(_on_upgrade_panel_mouse_entered)
	parent_ctrl.add_child(_mixer_panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_mixer_panel.add_child(vbox)

	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 6)
	vbox.add_child(header_row)

	var title_lbl: Label = _make_hud_label("AUDIO MIXER", 12, Color(0.45, 0.95, 1.0, 1.0))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(title_lbl)

	_mixer_act_label = _make_hud_label("ACT 1", 11, Color(1.0, 0.82, 0.34, 1.0))
	header_row.add_child(_mixer_act_label)

	_master_mute_button = Button.new()
	_master_mute_button.text = "MUTE ALL"
	_master_mute_button.custom_minimum_size = Vector2(76.0, 24.0)
	_master_mute_button.focus_mode = Control.FOCUS_NONE
	_master_mute_button.add_theme_font_size_override("font_size", 10)
	_master_mute_button.pressed.connect(_on_master_mute_pressed)
	header_row.add_child(_master_mute_button)

	# Music slider row
	var music_row: HBoxContainer = HBoxContainer.new()
	music_row.add_theme_constant_override("separation", 6)
	vbox.add_child(music_row)

	var music_lbl: Label = _make_hud_label("MUSIC", 11, Color(0.76, 0.88, 1.0, 1.0))
	music_lbl.custom_minimum_size = Vector2(44.0, 0.0)
	music_row.add_child(music_lbl)

	_music_slider = HSlider.new()
	_music_slider.min_value = 0.0
	_music_slider.max_value = 1.0
	_music_slider.step = 0.05
	_music_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_music_slider.focus_mode = Control.FOCUS_NONE
	_music_slider.value_changed.connect(_on_music_volume_changed)
	_music_slider.drag_ended.connect(_on_audio_slider_drag_ended)
	music_row.add_child(_music_slider)

	_music_value_label = _make_hud_label("65%", 11, Color(0.88, 0.96, 1.0, 1.0))
	_music_value_label.custom_minimum_size = Vector2(34.0, 0.0)
	_music_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	music_row.add_child(_music_value_label)

	_music_mute_button = Button.new()
	_music_mute_button.custom_minimum_size = Vector2(42.0, 24.0)
	_music_mute_button.focus_mode = Control.FOCUS_NONE
	_music_mute_button.add_theme_font_size_override("font_size", 10)
	_music_mute_button.pressed.connect(_on_music_mute_pressed)
	music_row.add_child(_music_mute_button)

	# SFX slider row
	var sfx_row: HBoxContainer = HBoxContainer.new()
	sfx_row.add_theme_constant_override("separation", 6)
	vbox.add_child(sfx_row)

	var sfx_lbl: Label = _make_hud_label("SFX", 11, Color(0.76, 0.88, 1.0, 1.0))
	sfx_lbl.custom_minimum_size = Vector2(44.0, 0.0)
	sfx_row.add_child(sfx_lbl)

	_sfx_slider = HSlider.new()
	_sfx_slider.min_value = 0.0
	_sfx_slider.max_value = 1.0
	_sfx_slider.step = 0.05
	_sfx_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sfx_slider.focus_mode = Control.FOCUS_NONE
	_sfx_slider.value_changed.connect(_on_sfx_volume_changed)
	_sfx_slider.drag_ended.connect(_on_audio_slider_drag_ended)
	sfx_row.add_child(_sfx_slider)

	_sfx_value_label = _make_hud_label("80%", 11, Color(0.88, 0.96, 1.0, 1.0))
	_sfx_value_label.custom_minimum_size = Vector2(34.0, 0.0)
	_sfx_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sfx_row.add_child(_sfx_value_label)

	_sfx_mute_button = Button.new()
	_sfx_mute_button.custom_minimum_size = Vector2(42.0, 24.0)
	_sfx_mute_button.focus_mode = Control.FOCUS_NONE
	_sfx_mute_button.add_theme_font_size_override("font_size", 10)
	_sfx_mute_button.pressed.connect(_on_sfx_mute_pressed)
	sfx_row.add_child(_sfx_mute_button)

	_sync_mixer_ui()


func _sync_mixer_ui() -> void:
	if _sfx == null:
		return
	_sync_mute_button()
	if _mixer_act_label != null:
		_mixer_act_label.text = _sfx.get_track_label()
	if _music_slider != null:
		_music_slider.set_value_no_signal(_sfx.get_music_volume())
	if _music_value_label != null:
		_music_value_label.text = "%d%%" % int(round(_sfx.get_music_volume() * 100.0))
	if _sfx_slider != null:
		_sfx_slider.set_value_no_signal(_sfx.get_sfx_volume())
	if _sfx_value_label != null:
		_sfx_value_label.text = "%d%%" % int(round(_sfx.get_sfx_volume() * 100.0))
	if _master_mute_button != null:
		var mm: bool = _sfx.is_muted()
		_master_mute_button.text = "UNMUTE" if mm else "MUTE ALL"
		var ms: StyleBoxFlat = _mixer_off_style if mm else _mixer_on_style
		_master_mute_button.add_theme_stylebox_override("normal", ms)
		_master_mute_button.add_theme_stylebox_override("hover", ms)
		_master_mute_button.add_theme_stylebox_override("pressed", ms)
	if _music_mute_button != null:
		var mum: bool = _sfx.is_music_muted()
		_music_mute_button.text = "OFF" if mum else "ON"
		var mus: StyleBoxFlat = _mixer_off_style if mum else _mixer_on_style
		_music_mute_button.add_theme_stylebox_override("normal", mus)
		_music_mute_button.add_theme_stylebox_override("hover", mus)
		_music_mute_button.add_theme_stylebox_override("pressed", mus)
	if _sfx_mute_button != null:
		var sm: bool = _sfx.is_sfx_muted()
		_sfx_mute_button.text = "OFF" if sm else "ON"
		var ss: StyleBoxFlat = _mixer_off_style if sm else _mixer_on_style
		_sfx_mute_button.add_theme_stylebox_override("normal", ss)
		_sfx_mute_button.add_theme_stylebox_override("hover", ss)
		_sfx_mute_button.add_theme_stylebox_override("pressed", ss)


func _on_master_mute_pressed() -> void:
	if _sfx == null:
		return
	_sfx.toggle_mute()
	_sync_mixer_ui()
	_save_game()


func _on_music_mute_pressed() -> void:
	if _sfx == null:
		return
	_sfx.toggle_music_mute()
	_sync_mixer_ui()
	_save_game()


func _on_sfx_mute_pressed() -> void:
	if _sfx == null:
		return
	_sfx.toggle_sfx_mute()
	_sync_mixer_ui()
	_save_game()


func _on_music_volume_changed(value: float) -> void:
	if _sfx == null:
		return
	_sfx.set_music_volume(value)
	if _music_value_label != null:
		_music_value_label.text = "%d%%" % int(round(value * 100.0))


func _on_sfx_volume_changed(value: float) -> void:
	if _sfx == null:
		return
	_sfx.set_sfx_volume(value)
	if _sfx_value_label != null:
		_sfx_value_label.text = "%d%%" % int(round(value * 100.0))


func _on_audio_slider_drag_ended(_value_changed: bool) -> void:
	_save_game()


func _on_reset_save_pressed() -> void:
	if _reset_confirm_timer > 0.0:
		_reset_confirm_timer = 0.0
		_sync_reset_button()
		_on_reset_requested()
		return
	_reset_confirm_timer = RESET_CONFIRM_TIMEOUT
	_sync_reset_button()


func _update_reset_confirm_timer(delta: float) -> void:
	if _reset_confirm_timer <= 0.0:
		return
	_reset_confirm_timer = maxf(0.0, _reset_confirm_timer - delta)
	if _reset_confirm_timer <= 0.0:
		_sync_reset_button()


func _sync_reset_button() -> void:
	if _reset_save_button == null:
		return
	if _reset_confirm_timer > 0.0:
		_reset_save_button.text = "Confirm"
		_reset_save_button.add_theme_stylebox_override("normal", _reset_confirm_style)
		_reset_save_button.add_theme_stylebox_override("hover", _reset_confirm_style)
		_reset_save_button.add_theme_stylebox_override("pressed", _reset_confirm_style)
		_reset_save_button.add_theme_color_override("font_color", Color(1.0, 0.72, 0.68, 1.0))
	else:
		_reset_save_button.text = "Reset?"
		_reset_save_button.add_theme_stylebox_override("normal", _reset_normal_style)
		_reset_save_button.add_theme_stylebox_override("hover", _reset_normal_style)
		_reset_save_button.add_theme_stylebox_override("pressed", _reset_normal_style)
		_reset_save_button.add_theme_color_override("font_color", Color(0.84, 0.88, 0.96, 1.0))


func _on_upgrade_panel_mouse_entered() -> void:
	if _sim != null:
		_sim.clear_hover()


func _on_reset_requested() -> void:
	_delete_save()
	_clear_dynamic_views()
	_is_intro_open = false
	if _intro_modal != null:
		_intro_modal.hide_modal()
	_act2_banner_timer = 0.0
	_shake_trauma = 0.0
	_autosave_timer = 0.0
	if _camera != null:
		_camera.offset = Vector2.ZERO
	if _act2_banner != null:
		_act2_banner.visible = false
	_sim.reset_run()
	_sync_music_act()
	_build_graph_views()
	_victory_modal.hide_modal()
	_sync_views(0.0)


func _save_game() -> void:
	if _sim == null:
		return
	var data: Dictionary = _sim.to_dict()
	if _sfx != null:
		data["audio"] = _sfx.to_dict()
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(data))


func _load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return false
	var raw_text: String = file.get_as_text()
	if raw_text.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed as Dictionary
	if not _sim.from_dict(data):
		return false
	if _sfx != null:
		_sfx.from_dict(data)
	return true


func _delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _handle_sim_events() -> void:
	var events: Array[GraphState.SimEvent] = _sim.consume_events()
	for ev: GraphState.SimEvent in events:
		match ev.kind:
			GraphState.EventKind.PACKET_SPAWNED:
				if _node_views.has(ev.node_id):
					var gen_view: NodeView = _node_views[ev.node_id] as NodeView
					gen_view.trigger_pulse(
						0.55 if ev.is_burst else 0.30,
						Color(1.9, 0.5, 1.5, 1.0) if ev.is_burst else Color(0.25, 1.25, 1.6, 1.0)
					)
			GraphState.EventKind.PACKET_ROUTED:
				if _node_views.has(ev.node_id):
					var rtr_view: NodeView = _node_views[ev.node_id] as NodeView
					rtr_view.trigger_pulse(0.35, Color(1.5, 0.85, 0.25, 1.0))
			GraphState.EventKind.PACKET_DELIVERED:
				if _node_views.has(ev.node_id):
					var sink_view: NodeView = _node_views[ev.node_id] as NodeView
					sink_view.trigger_pulse(0.65, Color(0.35, 1.5, 0.85, 1.0))
				var deliv_text: String = ("+%s (2x!)" % _format_bytes(ev.amount)) if ev.is_burst else ("+%s" % _format_bytes(ev.amount))
				var jitter_x: float = _shake_rng.randf_range(-26.0, 26.0)
				_spawn_popup(deliv_text, ev.position + Vector2(jitter_x, -56.0), Color(0.45, 1.25, 0.85, 1.0), 14, true)
				if _sfx != null:
					_sfx.play("packet_deliver")
			GraphState.EventKind.ANOMALY_CLICKED:
				_spawn_ring(ev.position, 14.0, 88.0, Color(2.0, 1.45, 0.25, 1.0), 0.50)
				_spawn_ring(ev.position, 8.0, 62.0, Color(2.2, 0.35, 1.6, 1.0), 0.42)
				_spawn_particle_burst(ev.position, Color(2.0, 1.45, 0.30, 1.0))
				_spawn_popup(
					"+%s BURST!" % _format_bytes(ev.amount),
					ev.position + Vector2(0.0, -24.0),
					Color(2.0, 1.55, 0.35, 1.0),
					19,
					false
				)
				if ev.node_id == "manual":
					_add_screen_shake(0.42)
					if _sfx != null:
						_sfx.play("anomaly_click")
				elif ev.node_id == "magnet":
					if _sfx != null:
						_sfx.play("anomaly_magnet")
			GraphState.EventKind.ACT2_UNLOCKED:
				_spawn_ring(ev.position, 32.0, 260.0, Color(2.2, 0.22, 0.26, 1.0), 1.40)
				_spawn_ring(ev.position, 16.0, 180.0, Color(2.0, 0.45, 0.20, 1.0), 1.10)
				_act2_banner_timer = 8.5
				if _act2_banner != null:
					_act2_banner_label.text = "ACT 2 UNLOCKED: RED VIRUSES INBOUND — CLICK TO PURGE OR DEPLOY FIREWALL (TOPO)"
					_act2_banner.visible = true
					_act2_banner.modulate.a = 1.0
				_add_screen_shake(0.55)
				if _sfx != null:
					_sfx.play("overheat_warn")
					_sfx.set_music_act(2, _music_unlocked)
					_sync_mixer_ui()
				_show_act_tutorial(2)
			GraphState.EventKind.ACT3_UNLOCKED:
				_spawn_ring(ev.position, 32.0, 280.0, Color(1.9, 0.35, 2.2, 1.0), 1.50)
				_spawn_ring(ev.position, 18.0, 210.0, Color(2.2, 0.22, 0.28, 1.0), 1.20)
				_act2_banner_timer = 8.5
				if _act2_banner != null:
					_act2_banner_label.text = "ACT 3 UNLOCKED: ROGUE AI AGENTS — CLICK HIJACKED NODES 3x & PREPARE FOR SWARMS"
					_act2_banner.visible = true
					_act2_banner.modulate.a = 1.0
				_add_screen_shake(0.60)
				if _sfx != null:
					_sfx.play("overheat_warn")
					_sfx.set_music_act(3, _music_unlocked)
					_sync_mixer_ui()
				_show_act_tutorial(3)
			GraphState.EventKind.AGENT_HIJACK_STARTED:
				_spawn_ring(ev.position, 44.0, 130.0, Color(1.9, 0.32, 2.2, 1.0), 0.70)
				_spawn_popup("HIJACKED! CLICK 3x", ev.position + Vector2(0.0, -76.0), Color(1.9, 0.55, 2.2, 1.0), 17, false)
				_add_screen_shake(0.35)
				if _sfx != null:
					_sfx.play("overheat_warn")
			GraphState.EventKind.AGENT_HIJACK_HIT:
				_spawn_particle_burst(ev.position, Color(1.9, 0.45, 2.2, 1.0))
				_spawn_popup("PURGING...", ev.position + Vector2(0.0, -64.0), Color(1.8, 0.72, 2.2, 1.0), 15, false)
				_add_screen_shake(0.22)
				if _sfx != null:
					_sfx.play("virus_purge")
			GraphState.EventKind.AGENT_EVICTED:
				_spawn_ring(ev.position, 24.0, 118.0, Color(2.0, 1.55, 0.35, 1.0) if ev.is_burst else Color(1.8, 0.45, 2.2, 1.0), 0.60)
				_spawn_particle_burst(ev.position, Color(2.0, 1.55, 0.35, 1.0) if ev.is_burst else Color(1.8, 0.45, 2.2, 1.0))
				_spawn_popup("OVERCLOCK 2.5x!" if ev.is_burst else "AGENT EVICTED!", ev.position + Vector2(0.0, -72.0), Color(2.0, 1.65, 0.40, 1.0), 17, false)
				if _sfx != null:
					if ev.node_id == "sandbox_1":
						_sfx.play("virus_purge_auto")
					else:
						_sfx.play("virus_purge")
			GraphState.EventKind.SWARM_WARNING:
				if _sfx != null:
					_sfx.play("overheat_warn")
			GraphState.EventKind.SWARM_STARTED:
				_spawn_ring(ev.position, 32.0, 260.0, Color(2.2, 0.20, 0.24, 1.0), 1.0)
				_add_screen_shake(0.50)
				if _sfx != null:
					_sfx.play("virus_hit")
			GraphState.EventKind.SWARM_SURVIVED:
				_spawn_particle_burst(ev.position, Color(2.0, 1.65, 0.35, 1.0))
				var sw_text: String = ("BOUNTY +%s!" % _format_bytes(ev.amount)) if ev.amount > 0.0 else "SWARM SURVIVED!"
				_spawn_popup(sw_text, ev.position + Vector2(0.0, -82.0), Color(2.0, 1.65, 0.38, 1.0), 19, false)
				if _sfx != null:
					_sfx.play("upgrade_buy")
			GraphState.EventKind.THERMAL_CAPACITOR_FIRED:
				_spawn_ring(ev.position, 38.0, 118.0, Color(0.35, 1.75, 2.2, 1.0), 0.55)
				_spawn_particle_burst(ev.position, Color(0.35, 1.75, 2.2, 1.0))
				_spawn_popup("HEAT DUMP -50%", ev.position + Vector2(0.0, -68.0), Color(0.45, 1.75, 2.2, 1.0), 15, false)
				if _sfx != null:
					_sfx.play("upgrade_buy")
			GraphState.EventKind.VIRUS_PURGED:
				_spawn_ring(ev.position, 12.0, 74.0, Color(1.9, 0.72, 0.22, 1.0), 0.40)
				_spawn_particle_burst(ev.position, Color(2.2, 0.32, 0.24, 1.0))
				var purge_text: String = ("PURGED +%s" % _format_bytes(ev.amount)) if ev.is_burst else "PURGED!"
				_spawn_popup(purge_text, ev.position + Vector2(0.0, -26.0), Color(1.8, 0.90, 0.30, 1.0), 16, false)
				if _sfx != null:
					if ev.node_id == "firewall_1":
						_sfx.play("virus_purge_auto")
					else:
						_sfx.play("virus_purge")
			GraphState.EventKind.VIRUS_BREACHED:
				_spawn_ring(ev.position, 24.0, 136.0, Color(2.2, 0.18, 0.22, 1.0), 0.65)
				_spawn_particle_burst(ev.position, Color(2.2, 0.18, 0.22, 1.0))
				_spawn_popup("THROTTLE -50%!", ev.position + Vector2(0.0, -76.0), Color(2.2, 0.25, 0.28, 1.0), 18, false)
				_add_screen_shake(0.65)
				if _sfx != null:
					_sfx.play("virus_hit")
			GraphState.EventKind.ROUTER_OVERHEATED:
				_spawn_ring(ev.position, 52.0, 132.0, Color(2.0, 0.25, 0.30, 1.0), 0.65)
				_spawn_popup("OVERHEAT!", ev.position + Vector2(0.0, -78.0), Color(2.0, 0.35, 0.35, 1.0), 18, false)
				if _sfx != null:
					_sfx.play("overheat_warn")
			GraphState.EventKind.ROUTER_COOLED:
				_spawn_ring(ev.position, 52.0, 118.0, Color(0.35, 1.65, 1.9, 1.0), 0.55)
				_spawn_popup("COOLED", ev.position + Vector2(0.0, -78.0), Color(0.45, 1.55, 1.85, 1.0), 16, false)
			GraphState.EventKind.UPGRADE_PURCHASED:
				if _sfx != null:
					_sfx.play("upgrade_buy")
			GraphState.EventKind.NODE_UNLOCKED:
				_spawn_ring(ev.position, 24.0, 110.0, Color(0.35, 1.65, 2.1, 1.0), 0.70)
				_spawn_popup("ONLINE!", ev.position + Vector2(0.0, -64.0), Color(0.55, 1.6, 2.0, 1.0), 18, false)
			GraphState.EventKind.SINGULARITY_REACHED:
				_spawn_ring(ev.position, 20.0, 280.0, Color(2.0, 1.55, 0.35, 1.0), 0.90)
				_spawn_ring(ev.position, 10.0, 220.0, Color(2.2, 0.35, 1.6, 1.0), 0.75)
				_spawn_particle_burst(ev.position, Color(2.0, 1.65, 0.35, 1.0))
				_spawn_particle_burst(ev.position + Vector2(-90.0, 20.0), Color(2.2, 0.45, 1.6, 1.0))
				_spawn_particle_burst(ev.position + Vector2(90.0, -20.0), Color(0.45, 1.8, 2.2, 1.0))
				_add_screen_shake(1.0)
				if _sfx != null:
					_sfx.play("singularity")
					_sfx.set_music_act(SfxManager.MUSIC_ACT_SINGULARITY, _music_unlocked)
					_sync_mixer_ui()
				_save_game()
				_victory_modal.show_summary(_sim.state)


func _sync_views(delta: float) -> void:
	if _act2_banner != null:
		if _sim.state.swarm_active_timer > 0.0:
			_act2_banner.visible = true
			_act2_banner_label.text = "AI SWARM ACTIVE (%.1fs) — VENT FW-01 & PURGE VIRUSES!" % _sim.state.swarm_active_timer
			_act2_banner.modulate.a = 0.85 + 0.15 * sin(_sim.state.elapsed_time * 14.0)
		elif _sim.state.swarm_warning_timer > 0.0:
			_act2_banner.visible = true
			_act2_banner_label.text = "WARNING: AI SWARM IN %.1fs — READY FIREWALL & VENTING!" % _sim.state.swarm_warning_timer
			_act2_banner.modulate.a = 0.82 + 0.18 * sin(_sim.state.elapsed_time * 12.0)
		elif _act2_banner_timer > 0.0:
			_act2_banner_timer = maxf(0.0, _act2_banner_timer - delta)
			if _act2_banner_timer <= 0.0:
				_act2_banner.visible = false
			else:
				var fade: float = clampf(_act2_banner_timer / 1.5, 0.0, 1.0)
				var pulse: float = 0.82 + 0.18 * sin(_sim.state.elapsed_time * 8.0)
				_act2_banner.modulate.a = fade * pulse
		else:
			_act2_banner.visible = false

	var alive_edge_ids: Dictionary = {}
	for edge_data: GraphState.GraphEdgeData in _sim.state.edges:
		alive_edge_ids[edge_data.id] = true
		_ensure_edge_view(edge_data)
		var ev: EdgeView = _edge_views[edge_data.id] as EdgeView
		var router_ref: GraphState.GraphNodeData = _find_edge_router(edge_data)
		var is_hot: bool = router_ref.is_overheated if router_ref != null else false
		var heat_ratio: float = router_ref.get_heat_ratio() if router_ref != null else 0.0
		ev.sync_from_sim(edge_data, is_hot, heat_ratio, _sim.state.elapsed_time)

	var stale_edge_ids: Array[String] = []
	for edge_id_key: Variant in _edge_views.keys():
		var edge_id: String = str(edge_id_key)
		if not alive_edge_ids.has(edge_id):
			stale_edge_ids.append(edge_id)
	for stale_edge_id: String in stale_edge_ids:
		var old_ev: EdgeView = _edge_views[stale_edge_id] as EdgeView
		old_ev.queue_free()
		_edge_views.erase(stale_edge_id)

	for node_data: GraphState.GraphNodeData in _sim.state.nodes:
		_ensure_node_view(node_data)
		var nv: NodeView = _node_views[node_data.id] as NodeView
		nv.sync_from_sim(node_data, delta, _sim.state.virus_throttle_timer)

	var alive_ids: Dictionary = {}
	for pkt: GraphState.PacketData in _sim.state.packets:
		alive_ids[pkt.id] = true
		var pv: PacketView = null
		if _packet_views.has(pkt.id):
			pv = _packet_views[pkt.id] as PacketView
		else:
			pv = PacketView.new()
			pv.setup(pkt)
			_packets_root.add_child(pv)
			_packet_views[pkt.id] = pv
		pv.sync_from_sim(_sim.state.get_packet_world_position(pkt), delta)

	var stale_ids: Array[int] = []
	for pkt_id_key: Variant in _packet_views.keys():
		var pkt_id: int = int(pkt_id_key)
		if not alive_ids.has(pkt_id):
			stale_ids.append(pkt_id)
	for stale_id: int in stale_ids:
		var old_pv: PacketView = _packet_views[stale_id] as PacketView
		old_pv.queue_free()
		_packet_views.erase(stale_id)

	_sync_hud(_find_hottest_router())
	if _upgrade_panel != null:
		_upgrade_panel.sync_from_sim(_sim)


func _find_edge_router(edge_data: GraphState.GraphEdgeData) -> GraphState.GraphNodeData:
	var to_node: GraphState.GraphNodeData = _sim.state.get_node(edge_data.to_node_id)
	if to_node != null and (to_node.kind == GraphState.NodeKind.ROUTER or to_node.kind == GraphState.NodeKind.FIREWALL or to_node.kind == GraphState.NodeKind.SANDBOX):
		return to_node
	var from_node: GraphState.GraphNodeData = _sim.state.get_node(edge_data.from_node_id)
	if from_node != null and (from_node.kind == GraphState.NodeKind.ROUTER or from_node.kind == GraphState.NodeKind.FIREWALL or from_node.kind == GraphState.NodeKind.SANDBOX):
		return from_node
	return null


func _find_hottest_router() -> GraphState.GraphNodeData:
	var hottest: GraphState.GraphNodeData = null
	var best_ratio: float = -1.0
	for item: GraphState.GraphNodeData in _sim.state.nodes:
		if item.kind != GraphState.NodeKind.ROUTER and item.kind != GraphState.NodeKind.FIREWALL and item.kind != GraphState.NodeKind.SANDBOX:
			continue
		var ratio: float = item.get_heat_ratio()
		if hottest == null or (item.is_overheated and not hottest.is_overheated) or ratio > best_ratio:
			hottest = item
			best_ratio = ratio
	return hottest


func _sync_hud(router: GraphState.GraphNodeData) -> void:
	_bytes_label.text = "BYTES: %s" % _format_bytes(_sim.state.total_bytes)
	if _sim.state.virus_throttle_timer > 0.0:
		_bps_label.text = "RATE: %s [THROTTLED %.1fs]" % [_format_bps(_sim.state.current_bytes_per_sec), _sim.state.virus_throttle_timer]
		_bps_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.28, 1.0))
		if _ddos_badge != null:
			_ddos_badge.visible = true
			_ddos_badge.modulate.a = 0.80 + 0.20 * sin(_sim.state.elapsed_time * 12.0)
			_ddos_badge_label.text = "DDOS THROTTLE -50%% (%.1fs)" % _sim.state.virus_throttle_timer
	elif _sim.state.overclock_timer > 0.0:
		_bps_label.text = "RATE: %s [OVERCLOCK %.1fs]" % [_format_bps(_sim.state.current_bytes_per_sec), _sim.state.overclock_timer]
		_bps_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.30, 1.0))
		if _ddos_badge != null:
			_ddos_badge.visible = false
	else:
		_bps_label.text = "RATE: %s" % _format_bps(_sim.state.current_bytes_per_sec)
		_bps_label.add_theme_color_override("font_color", Color(0.48, 1.0, 0.76, 1.0))
		if _ddos_badge != null:
			_ddos_badge.visible = false
	_anomalies_label.text = "ANOMALIES: %d" % _sim.state.total_anomalies_clicked

	if _hint_label != null:
		if _sim.state.act3_unlocked:
			if not _sim.upgrades.has_sandbox():
				_hint_label.text = "ACT 3: CLICK HIJACKED NODES 3x TO EVICT  •  DEPLOY SANDBOX & CAPACITOR"
			else:
				_hint_label.text = "SANDBOX ACTIVE (HOVER TO VENT)  •  SURVIVE SWARMS FOR BOUNTIES"
		elif not _sim.state.act2_unlocked:
			_hint_label.text = "HOVER ROUTER/COOLER TO VENT  •  CLICK ANOMALIES FOR BURST"
		elif not _sim.upgrades.has_firewall():
			_hint_label.text = "ACT 2: CLICK RED VIRUSES TO PURGE (-50% ON BREACH)  •  UNLOCK FIREWALL IN TOPO"
		else:
			_hint_label.text = "FIREWALL ONLINE (HOVER TO VENT)  •  UNLOCK PACKET RECLAMATION IN TOPO"

	var mins: int = int(floor(_sim.state.elapsed_time / 60.0))
	var secs: int = int(floor(_sim.state.elapsed_time)) % 60
	_time_label.text = "TIME: %02d:%02d" % [mins, secs]

	if router == null:
		return
	_heat_title_label.text = "%s THERMAL" % router.label
	var ratio: float = router.get_heat_ratio()
	var pct: int = int(round(ratio * 100.0))
	_heat_value_label.text = "%d%%" % pct
	_heat_bar.value = ratio * 100.0

	if router.is_overheated:
		_heat_status_label.text = "OVERHEAT!"
		_heat_status_label.add_theme_color_override("font_color", Color(1.0, 0.30, 0.34, 1.0))
		_heat_fill_style.bg_color = Color(1.0, 0.22, 0.28, 1.0)
	elif router.is_hovered and router.heat > 0.5:
		_heat_status_label.text = "VENTING"
		_heat_status_label.add_theme_color_override("font_color", Color(0.38, 1.0, 1.0, 1.0))
		_heat_fill_style.bg_color = Color(0.30, 0.95, 1.0, 1.0)
	elif ratio >= PacketSim.WARM_HEAT_THRESHOLD:
		_heat_status_label.text = "WARM"
		_heat_status_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.22, 1.0))
		_heat_fill_style.bg_color = Color(1.0, 0.68, 0.16, 1.0)
	else:
		_heat_status_label.text = "NOMINAL"
		_heat_status_label.add_theme_color_override("font_color", Color(0.38, 0.95, 0.88, 1.0))
		_heat_fill_style.bg_color = Color(0.22, 0.95, 0.88, 1.0)


func _spawn_ring(pos: Vector2, start_r: float, end_r: float, color: Color, life: float) -> void:
	var ring: PulseRing = PulseRing.new()
	ring.position = pos
	ring.radius = start_r
	ring.max_radius = end_r
	ring.color = color
	ring.life = life
	_effects_root.add_child(ring)


func _spawn_popup(
	text: String,
	pos: Vector2,
	color: Color,
	font_size: int,
	is_sink_popup: bool = false
) -> void:
	if _popup_pool.is_empty():
		return
	var chosen: FloatingPopup = null
	if is_sink_popup:
		var active_sinks: int = 0
		var oldest_sink: FloatingPopup = null
		for p: FloatingPopup in _popup_pool:
			if p.active and p.is_sink_popup:
				active_sinks += 1
				if oldest_sink == null or p.spawn_seq < oldest_sink.spawn_seq:
					oldest_sink = p
		if active_sinks >= MAX_SINK_POPUPS and oldest_sink != null:
			chosen = oldest_sink

	if chosen == null:
		for p: FloatingPopup in _popup_pool:
			if not p.active:
				chosen = p
				break

	if chosen == null:
		var oldest_any: FloatingPopup = null
		var oldest_sink_any: FloatingPopup = null
		for p: FloatingPopup in _popup_pool:
			if p.is_sink_popup and (oldest_sink_any == null or p.spawn_seq < oldest_sink_any.spawn_seq):
				oldest_sink_any = p
			if oldest_any == null or p.spawn_seq < oldest_any.spawn_seq:
				oldest_any = p
		chosen = oldest_sink_any if oldest_sink_any != null else oldest_any

	if chosen != null:
		_popup_seq += 1
		chosen.activate(text, pos, color, font_size, is_sink_popup, _popup_seq)


func _spawn_particle_burst(pos: Vector2, color: Color) -> void:
	if _particle_pool.is_empty():
		return
	var burst: GPUParticles2D = _particle_pool[_particle_index]
	_particle_index = (_particle_index + 1) % _particle_pool.size()
	burst.position = pos
	var mat: ParticleProcessMaterial = burst.process_material as ParticleProcessMaterial
	if mat != null:
		mat.color = color
	burst.restart()
	burst.emitting = true


func _add_screen_shake(amount: float) -> void:
	_shake_trauma = clampf(_shake_trauma + amount, 0.0, 1.0)


func _update_screen_shake(delta: float) -> void:
	if _camera == null:
		return
	if _shake_trauma <= 0.0:
		if _camera.offset != Vector2.ZERO:
			_camera.offset = Vector2.ZERO
		return
	var mag: float = MAX_SHAKE_OFFSET * _shake_trauma * _shake_trauma
	_camera.offset = Vector2(
		_shake_rng.randf_range(-mag, mag),
		_shake_rng.randf_range(-mag, mag)
	)
	_shake_trauma = maxf(0.0, _shake_trauma - SHAKE_DECAY_RATE * delta)


func _make_panel_style(border_color: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.075, 0.13, 0.86)
	sb.border_color = border_color
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


func _make_hud_label(text: String, font_size: int, color: Color) -> Label:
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


func _format_bps(value: float) -> String:
	if value >= 1.0e12:
		return "%.2f TB/s" % (value / 1.0e12)
	if value >= 1.0e9:
		return "%.2f GB/s" % (value / 1.0e9)
	if value >= 1.0e6:
		return "%.2f MB/s" % (value / 1.0e6)
	if value >= 1.0e3:
		return "%.2f KB/s" % (value / 1.0e3)
	return "%.1f B/s" % value
