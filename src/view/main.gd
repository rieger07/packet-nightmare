extends Node2D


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

	func setup(text: String, start_pos: Vector2, color: Color, font_size: int) -> void:
		position = start_pos
		label = Label.new()
		label.text = text
		label.position = Vector2(-95.0, -14.0)
		label.size = Vector2(190.0, 28.0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", font_size)
		label.add_theme_color_override("font_color", color)
		add_child(label)

	func _process(delta: float) -> void:
		elapsed += delta
		if elapsed >= life:
			queue_free()
			return
		position += velocity * delta
		var t: float = clampf(elapsed / life, 0.0, 1.0)
		modulate.a = 1.0 - t * t


var _sim: PacketSim = null

var _edges_root: Node2D = null
var _packets_root: Node2D = null
var _nodes_root: Node2D = null
var _effects_root: Node2D = null

var _edge_views: Dictionary = {}
var _node_views: Dictionary = {}
var _packet_views: Dictionary = {}

var _bytes_label: Label = null
var _bps_label: Label = null
var _anomalies_label: Label = null
var _time_label: Label = null
var _heat_title_label: Label = null
var _heat_value_label: Label = null
var _heat_status_label: Label = null
var _heat_bar: ProgressBar = null
var _heat_fill_style: StyleBoxFlat = null
var _upgrade_panel: UpgradePanel = null
var _victory_modal: VictoryModal = null


func _ready() -> void:
	_sim = PacketSim.new()
	_sim.setup_milestone_1_graph()

	_build_layers()
	_build_graph_views()
	_build_hud()
	_sync_views(0.0)


func _unhandled_input(event: InputEvent) -> void:
	if _sim == null or _sim.state.is_victory:
		return
	if event is InputEventMouseMotion:
		_sim.set_pointer_position(get_global_mouse_position())
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var world_pos: Vector2 = get_global_mouse_position()
			_sim.try_click_at(world_pos)


func _process(delta: float) -> void:
	if _sim == null:
		return
	_sim.step(delta)
	_handle_sim_events()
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

	var hint_lbl: Label = _make_hud_label(
		"HOVER ROUTER/COOLER TO VENT  •  CLICK ANOMALIES FOR BURST",
		12,
		Color(0.76, 0.88, 1.0, 0.95)
	)
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_panel.add_child(hint_lbl)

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


func _on_upgrade_requested(upgrade_id: String) -> void:
	if _sim == null:
		return
	_sim.try_purchase_upgrade(upgrade_id)


func _on_upgrade_panel_mouse_entered() -> void:
	if _sim != null:
		_sim.clear_hover()


func _on_reset_requested() -> void:
	_clear_dynamic_views()
	_sim.reset_run()
	_build_graph_views()
	_victory_modal.hide_modal()
	_sync_views(0.0)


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
				var deliv_text: String = "+%d B (2x!)" % int(round(ev.amount)) if ev.is_burst else "+%d B" % int(round(ev.amount))
				_spawn_popup(deliv_text, ev.position + Vector2(0.0, -56.0), Color(0.45, 1.25, 0.85, 1.0), 14)
			GraphState.EventKind.ANOMALY_CLICKED:
				_spawn_ring(ev.position, 14.0, 88.0, Color(2.0, 1.45, 0.25, 1.0), 0.50)
				_spawn_ring(ev.position, 8.0, 62.0, Color(2.2, 0.35, 1.6, 1.0), 0.42)
				_spawn_popup(
					"+%d B BURST!" % int(round(ev.amount)),
					ev.position + Vector2(0.0, -24.0),
					Color(2.0, 1.55, 0.35, 1.0),
					19
				)
			GraphState.EventKind.ROUTER_OVERHEATED:
				_spawn_ring(ev.position, 52.0, 132.0, Color(2.0, 0.25, 0.30, 1.0), 0.65)
				_spawn_popup("OVERHEAT!", ev.position + Vector2(0.0, -78.0), Color(2.0, 0.35, 0.35, 1.0), 18)
			GraphState.EventKind.ROUTER_COOLED:
				_spawn_ring(ev.position, 52.0, 118.0, Color(0.35, 1.65, 1.9, 1.0), 0.55)
				_spawn_popup("COOLED", ev.position + Vector2(0.0, -78.0), Color(0.45, 1.55, 1.85, 1.0), 16)
			GraphState.EventKind.NODE_UNLOCKED:
				_spawn_ring(ev.position, 24.0, 110.0, Color(0.35, 1.65, 2.1, 1.0), 0.70)
				_spawn_popup("ONLINE!", ev.position + Vector2(0.0, -64.0), Color(0.55, 1.6, 2.0, 1.0), 18)
			GraphState.EventKind.SINGULARITY_REACHED:
				_spawn_ring(ev.position, 20.0, 280.0, Color(2.0, 1.55, 0.35, 1.0), 0.90)
				_spawn_ring(ev.position, 10.0, 220.0, Color(2.2, 0.35, 1.6, 1.0), 0.75)
				_victory_modal.show_summary(_sim.state)


func _sync_views(delta: float) -> void:
	for edge_data: GraphState.GraphEdgeData in _sim.state.edges:
		_ensure_edge_view(edge_data)
		var ev: EdgeView = _edge_views[edge_data.id] as EdgeView
		var router_ref: GraphState.GraphNodeData = _find_edge_router(edge_data)
		var is_hot: bool = router_ref.is_overheated if router_ref != null else false
		var heat_ratio: float = router_ref.get_heat_ratio() if router_ref != null else 0.0
		ev.sync_from_sim(edge_data, is_hot, heat_ratio, _sim.state.elapsed_time)

	for node_data: GraphState.GraphNodeData in _sim.state.nodes:
		_ensure_node_view(node_data)
		var nv: NodeView = _node_views[node_data.id] as NodeView
		nv.sync_from_sim(node_data, delta)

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
	if to_node != null and to_node.kind == GraphState.NodeKind.ROUTER:
		return to_node
	var from_node: GraphState.GraphNodeData = _sim.state.get_node(edge_data.from_node_id)
	if from_node != null and from_node.kind == GraphState.NodeKind.ROUTER:
		return from_node
	return null


func _find_hottest_router() -> GraphState.GraphNodeData:
	var hottest: GraphState.GraphNodeData = null
	var best_ratio: float = -1.0
	for item: GraphState.GraphNodeData in _sim.state.nodes:
		if item.kind != GraphState.NodeKind.ROUTER:
			continue
		var ratio: float = item.get_heat_ratio()
		if hottest == null or item.is_overheated and not hottest.is_overheated or ratio > best_ratio:
			hottest = item
			best_ratio = ratio
	return hottest


func _sync_hud(router: GraphState.GraphNodeData) -> void:
	_bytes_label.text = "BYTES: %d B" % int(round(_sim.state.total_bytes))
	_bps_label.text = "RATE: %.1f B/s" % _sim.state.current_bytes_per_sec
	_anomalies_label.text = "ANOMALIES: %d" % _sim.state.total_anomalies_clicked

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


func _spawn_popup(text: String, pos: Vector2, color: Color, font_size: int) -> void:
	var popup: FloatingPopup = FloatingPopup.new()
	popup.setup(text, pos, color, font_size)
	_effects_root.add_child(popup)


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
