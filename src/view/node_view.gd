class_name NodeView
extends Node2D

var _node_id: String = ""
var _kind: GraphState.NodeKind = GraphState.NodeKind.GENERATOR
var _radius: float = 48.0
var _accent_color: Color = Color(0.25, 1.2, 1.5, 1.0)
var _heat_ratio: float = 0.0
var _cooler_active: bool = false
var _is_hovered: bool = false
var _is_overheated: bool = false
var _ddos_timer: float = 0.0
var _hijack_hp: int = 0
var _hijack_max_hp: int = 3
var _base_body_color: Color = Color(0.0627451, 0.0862745, 0.145098, 0.96)

var _pulse_alpha: float = 0.0
var _pulse_radius_offset: float = 0.0
var _pulse_color: Color = Color(0.25, 1.2, 1.5, 1.0)
var _elapsed: float = 0.0

var _body_poly: Polygon2D = null
var _border_line: Line2D = null
var _id_label: Label = null
var _role_label: Label = null
var _metric_label: Label = null
var _vent_particles: GPUParticles2D = null


func setup(node_data: GraphState.GraphNodeData) -> void:
	_node_id = node_data.id
	_kind = node_data.kind
	_radius = node_data.radius
	position = node_data.position

	match _kind:
		GraphState.NodeKind.GENERATOR:
			_accent_color = Color(0.22, 1.30, 1.55, 1.0)
		GraphState.NodeKind.ROUTER:
			_accent_color = Color(0.25, 1.25, 1.15, 1.0)
		GraphState.NodeKind.SINK:
			_accent_color = Color(0.32, 1.45, 0.85, 1.0)
		GraphState.NodeKind.COOLER:
			_accent_color = Color(0.30, 1.45, 2.05, 1.0)
		GraphState.NodeKind.FIREWALL:
			_accent_color = Color(1.50, 0.62, 0.20, 1.0)
		GraphState.NodeKind.SANDBOX:
			_accent_color = Color(1.35, 0.45, 2.0, 1.0)

	var sides: int = 6
	var rot_offset: float = -PI * 0.5
	if _kind == GraphState.NodeKind.ROUTER:
		sides = 8
		rot_offset = 0.0
	elif _kind == GraphState.NodeKind.COOLER:
		sides = 4
		rot_offset = 0.0
	elif _kind == GraphState.NodeKind.FIREWALL or _kind == GraphState.NodeKind.SANDBOX:
		sides = 6
		rot_offset = 0.0
	var verts: PackedVector2Array = _build_polygon_points(sides, _radius, rot_offset)

	_body_poly = Polygon2D.new()
	_body_poly.polygon = verts
	if _kind == GraphState.NodeKind.COOLER:
		_base_body_color = Color(0.0509804, 0.0941176, 0.156863, 0.96)
	elif _kind == GraphState.NodeKind.FIREWALL:
		_base_body_color = Color(0.14, 0.075, 0.05, 0.96)
	elif _kind == GraphState.NodeKind.SANDBOX:
		_base_body_color = Color(0.10, 0.055, 0.16, 0.96)
	else:
		_base_body_color = Color(0.0627451, 0.0862745, 0.145098, 0.96)
	_body_poly.color = _base_body_color
	add_child(_body_poly)

	var border_pts: PackedVector2Array = verts.duplicate()
	border_pts.append(verts[0])
	_border_line = Line2D.new()
	_border_line.points = border_pts
	_border_line.width = 3.2
	_border_line.joint_mode = Line2D.LINE_JOINT_ROUND
	_border_line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_border_line.end_cap_mode = Line2D.LINE_CAP_ROUND
	_border_line.default_color = _accent_color
	add_child(_border_line)

	_role_label = _make_label(_kind_to_role_text(_kind), 10, Color(0.58, 0.72, 0.88, 0.92), Vector2(-60.0, -28.0))
	add_child(_role_label)

	_id_label = _make_label(node_data.label, 15, Color(0.95, 0.98, 1.0, 1.0), Vector2(-60.0, -10.0))
	add_child(_id_label)

	_metric_label = _make_label("", 11, _accent_color, Vector2(-64.0, 12.0))
	_metric_label.size = Vector2(128.0, 22.0)
	add_child(_metric_label)

	if _kind == GraphState.NodeKind.ROUTER or _kind == GraphState.NodeKind.FIREWALL or _kind == GraphState.NodeKind.SANDBOX:
		_setup_vent_particles(Color(0.45, 1.65, 1.95, 0.9))
	elif _kind == GraphState.NodeKind.COOLER:
		_setup_vent_particles(Color(0.35, 1.55, 2.20, 0.92))

	queue_redraw()


func trigger_pulse(intensity: float, color: Color) -> void:
	_pulse_alpha = clampf(intensity, 0.2, 1.0)
	_pulse_radius_offset = 4.0
	_pulse_color = color
	queue_redraw()


func sync_from_sim(node_data: GraphState.GraphNodeData, delta: float, virus_throttle_timer: float = 0.0) -> void:
	_elapsed += delta
	_heat_ratio = node_data.get_heat_ratio()
	_is_hovered = node_data.is_hovered
	_is_overheated = node_data.is_overheated
	_cooler_active = node_data.cooler_active_output > 0.1
	_ddos_timer = virus_throttle_timer
	_hijack_hp = node_data.hijack_hp
	_hijack_max_hp = node_data.hijack_max_hp

	if _pulse_alpha > 0.0:
		_pulse_alpha = maxf(0.0, _pulse_alpha - delta * 2.4)
		_pulse_radius_offset += delta * 62.0

	match _kind:
		GraphState.NodeKind.GENERATOR:
			_metric_label.text = "%.1f pkt/s" % node_data.effective_spawn_rate
			_metric_label.add_theme_color_override("font_color", Color(0.45, 0.95, 1.0, 1.0))
			_border_line.default_color = _accent_color * (0.95 + 0.1 * sin(_elapsed * 3.0))
		GraphState.NodeKind.ROUTER, GraphState.NodeKind.FIREWALL, GraphState.NodeKind.SANDBOX:
			var heat_col: Color = _compute_heat_color(_heat_ratio, _is_overheated)
			_accent_color = Color(1.75, 0.35, 2.2, 1.0) if _hijack_hp > 0 else heat_col
			var stress: float = 1.0 if _is_overheated else clampf((_heat_ratio - 0.45) / 0.55, 0.0, 1.0)
			if _hijack_hp > 0:
				stress = maxf(stress, 0.85)
			if stress > 0.0:
				var pulse_freq: float = lerpf(4.0, 14.0, stress)
				var pulse_amp: float = lerpf(0.015, 0.065, stress)
				var s: float = 1.0 + pulse_amp * sin(_elapsed * pulse_freq)
				scale = Vector2(s, s)
				_border_line.width = lerpf(3.2, 5.2, stress)
				var tint: Color = Color(0.26, 0.04, 0.30, 0.98) if _hijack_hp > 0 else Color(0.32, 0.05, 0.06, 0.98)
				_body_poly.color = _base_body_color.lerp(tint, stress * 0.78)
			else:
				scale = Vector2.ONE
				_border_line.width = 3.2
				_body_poly.color = _base_body_color

			if _hijack_hp > 0:
				var h_blink: float = 0.76 + 0.24 * sin(_elapsed * 16.0)
				_border_line.default_color = Color(1.9, 0.32, 2.2, 1.0) * h_blink
				_metric_label.text = "HIJACK %d/%d" % [_hijack_hp, _hijack_max_hp]
				_metric_label.add_theme_color_override("font_color", Color(1.0, 0.55, 1.0, 1.0))
			elif _is_overheated:
				var blink: float = 0.78 + 0.22 * sin(_elapsed * 14.0)
				_border_line.default_color = heat_col * blink
				_metric_label.text = "OVERHEAT!"
				_metric_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35, 1.0))
			elif _is_hovered and node_data.heat > 0.5:
				_border_line.default_color = Color(0.35, 1.55, 1.75, 1.0)
				_metric_label.text = "VENT %d%%" % int(round(_heat_ratio * 100.0))
				_metric_label.add_theme_color_override("font_color", Color(0.45, 1.0, 1.0, 1.0))
			else:
				var glow_boost: float = 1.0 + stress * 0.25 * (0.5 + 0.5 * sin(_elapsed * 9.0))
				_border_line.default_color = heat_col * glow_boost
				_metric_label.text = "HEAT %d%%" % int(round(_heat_ratio * 100.0))
				_metric_label.add_theme_color_override("font_color", heat_col.lightened(0.15))

			if _vent_particles != null:
				_vent_particles.emitting = _is_hovered and node_data.heat > 1.0
		GraphState.NodeKind.SINK:
			_metric_label.text = _format_bytes(node_data.total_bytes_delivered)
			if _ddos_timer > 0.0:
				var ddos_pulse: float = 0.78 + 0.22 * sin(_elapsed * 15.0)
				_accent_color = Color(2.1, 0.25, 0.25, 1.0)
				_border_line.default_color = _accent_color * ddos_pulse
				_border_line.width = 4.6
				_body_poly.color = _base_body_color.lerp(Color(0.32, 0.04, 0.06, 0.98), 0.72)
				_role_label.text = "DDOS -50%"
				_role_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.32, 1.0))
				_metric_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45, 1.0))
				var s_ddos: float = 1.0 + 0.04 * sin(_elapsed * 12.0)
				scale = Vector2(s_ddos, s_ddos)
			else:
				_accent_color = Color(0.32, 1.45, 0.85, 1.0)
				_border_line.default_color = _accent_color * (0.95 + 0.1 * sin(_elapsed * 2.5))
				_border_line.width = 3.2
				_body_poly.color = _base_body_color
				_role_label.text = "SINK"
				_role_label.add_theme_color_override("font_color", Color(0.58, 0.72, 0.88, 0.92))
				_metric_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.75, 1.0))
				scale = Vector2.ONE
		GraphState.NodeKind.COOLER:
			var frost_col: Color = Color(0.30, 1.45, 2.05, 1.0)
			if _is_hovered and _cooler_active:
				_border_line.default_color = frost_col * 1.25
				_metric_label.text = "BOOST -%.0f/s" % node_data.cooler_active_output
				_metric_label.add_theme_color_override("font_color", Color(0.65, 1.0, 1.0, 1.0))
			elif _cooler_active:
				_border_line.default_color = frost_col * (0.92 + 0.12 * sin(_elapsed * 5.0))
				_metric_label.text = "-%.0f/s" % node_data.cooler_active_output
				_metric_label.add_theme_color_override("font_color", Color(0.45, 0.96, 1.0, 1.0))
			else:
				_border_line.default_color = frost_col * 0.72
				_metric_label.text = "IDLE"
				_metric_label.add_theme_color_override("font_color", Color(0.50, 0.78, 0.92, 0.9))
			if _vent_particles != null:
				_vent_particles.emitting = _cooler_active or _is_hovered

	queue_redraw()


func _draw() -> void:
	var halo_alpha: float = 0.12
	if _kind == GraphState.NodeKind.ROUTER or _kind == GraphState.NodeKind.FIREWALL or _kind == GraphState.NodeKind.SANDBOX:
		halo_alpha = lerpf(0.12, 0.34, 1.0 if (_is_overheated or _hijack_hp > 0) else _heat_ratio)
	elif _kind == GraphState.NodeKind.SINK and _ddos_timer > 0.0:
		halo_alpha = 0.28 + 0.08 * sin(_elapsed * 14.0)
	var halo_col: Color = Color(_accent_color.r, _accent_color.g, _accent_color.b, halo_alpha)
	draw_circle(Vector2.ZERO, _radius + 12.0, halo_col)

	if _kind == GraphState.NodeKind.ROUTER or _kind == GraphState.NodeKind.FIREWALL or _kind == GraphState.NodeKind.SANDBOX:
		draw_arc(Vector2.ZERO, _radius + 10.0, 0.0, TAU, 48, Color(0.18, 0.24, 0.36, 0.65), 5.0, true)
		if _heat_ratio > 0.01:
			var arc_col: Color = _compute_heat_color(_heat_ratio, _is_overheated)
			draw_arc(
				Vector2.ZERO,
				_radius + 10.0,
				-PI * 0.5,
				-PI * 0.5 + TAU * _heat_ratio,
				48,
				arc_col,
				5.5,
				true
			)
		if _hijack_hp > 0:
			var spin: float = _elapsed * 3.8
			var lock_col: Color = Color(2.0, 0.32, 2.2, 0.92)
			for seg_i: int in range(6):
				var sa: float = spin + float(seg_i) * (TAU / 6.0)
				draw_arc(Vector2.ZERO, _radius + 20.0, sa, sa + 0.45, 10, lock_col, 3.5, true)
		if _is_overheated or _heat_ratio >= PacketSim.WARM_HEAT_THRESHOLD:
			var warn_pulse: float = 0.5 + 0.5 * sin(_elapsed * (13.0 if _is_overheated else 8.0))
			var warn_col: Color = Color(
				2.0 if _is_overheated else 1.8,
				0.26 if _is_overheated else 0.72,
				0.26 if _is_overheated else 0.18,
				(0.35 + 0.45 * warn_pulse)
			)
			draw_arc(Vector2.ZERO, _radius + 15.0 + warn_pulse * 5.0, 0.0, TAU, 48, warn_col, 2.2, true)
		if _is_hovered:
			var vent_pulse: float = 0.65 + 0.35 * sin(_elapsed * 10.0)
			var vent_col: Color = Color(0.35, 1.65, 1.85, 0.75 * vent_pulse)
			draw_arc(Vector2.ZERO, _radius + 18.0, 0.0, TAU, 48, vent_col, 2.5, true)
	elif _kind == GraphState.NodeKind.SINK and _ddos_timer > 0.0:
		var ratio_left: float = clampf(_ddos_timer / PacketSim.VIRUS_THROTTLE_DURATION, 0.0, 1.0)
		draw_arc(Vector2.ZERO, _radius + 11.0, 0.0, TAU, 48, Color(0.28, 0.06, 0.08, 0.75), 5.0, true)
		draw_arc(
			Vector2.ZERO,
			_radius + 11.0,
			-PI * 0.5,
			-PI * 0.5 + TAU * ratio_left,
			48,
			Color(2.2, 0.24, 0.26, 0.96),
			5.5,
			true
		)
	elif _kind == GraphState.NodeKind.COOLER:
		var seg_speed: float = 2.4 if _cooler_active else 0.7
		var base_angle: float = _elapsed * seg_speed
		var frost_ring: Color = Color(0.30, 1.55, 2.15, 0.75 if _cooler_active else 0.35)
		for i: int in range(4):
			var start_a: float = base_angle + float(i) * (PI * 0.5)
			draw_arc(Vector2.ZERO, _radius + 8.0, start_a, start_a + 0.9, 14, frost_ring, 2.5, true)
		if _is_hovered:
			var hover_pulse: float = 0.65 + 0.35 * sin(_elapsed * 10.0)
			draw_arc(
				Vector2.ZERO,
				_radius + 16.0,
				0.0,
				TAU,
				48,
				Color(0.45, 1.75, 2.25, 0.80 * hover_pulse),
				2.5,
				true
			)

	if _pulse_alpha > 0.0:
		var ring_col: Color = Color(_pulse_color.r, _pulse_color.g, _pulse_color.b, _pulse_alpha)
		draw_arc(Vector2.ZERO, _radius + _pulse_radius_offset, 0.0, TAU, 48, ring_col, 3.0, true)


func _setup_vent_particles(particle_color: Color) -> void:
	_vent_particles = GPUParticles2D.new()
	_vent_particles.amount = 24
	_vent_particles.lifetime = 0.65
	_vent_particles.emitting = false
	_vent_particles.one_shot = false
	_vent_particles.explosiveness = 0.0

	var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mat.emission_ring_radius = _radius + 6.0
	mat.emission_ring_inner_radius = _radius + 2.0
	mat.emission_ring_height = 0.0
	mat.emission_ring_axis = Vector3(0.0, 0.0, 1.0)
	mat.spread = 180.0
	mat.direction = Vector3(0.0, -1.0, 0.0)
	mat.gravity = Vector3.ZERO
	mat.initial_velocity_min = 38.0
	mat.initial_velocity_max = 88.0
	mat.scale_min = 2.0
	mat.scale_max = 4.0
	mat.color = particle_color
	_vent_particles.process_material = mat
	add_child(_vent_particles)


func _build_polygon_points(sides: int, radius: float, rot_offset: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(sides):
		var angle: float = rot_offset + TAU * float(i) / float(sides)
		pts.append(Vector2(cos(angle), sin(angle)) * radius)
	return pts


func _compute_heat_color(ratio: float, overheated: bool) -> Color:
	if overheated:
		return Color(2.0, 0.25, 0.30, 1.0)
	var cool: Color = Color(0.25, 1.25, 1.15, 1.0)
	var warm: Color = Color(1.65, 0.98, 0.18, 1.0)
	var hot: Color = Color(1.90, 0.32, 0.26, 1.0)
	if ratio < 0.5:
		return cool.lerp(warm, ratio / 0.5)
	return warm.lerp(hot, (ratio - 0.5) / 0.5)


func _kind_to_role_text(kind: GraphState.NodeKind) -> String:
	match kind:
		GraphState.NodeKind.GENERATOR:
			return "GENERATOR"
		GraphState.NodeKind.ROUTER:
			return "ROUTER"
		GraphState.NodeKind.SINK:
			return "SINK"
		GraphState.NodeKind.COOLER:
			return "COOLER"
		GraphState.NodeKind.FIREWALL:
			return "FIREWALL"
		GraphState.NodeKind.SANDBOX:
			return "SANDBOX"
	return "NODE"


func _make_label(text: String, font_size: int, color: Color, pos: Vector2) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.size = Vector2(120.0, 22.0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _format_bytes(value: float) -> String:
	if value >= 1.0e15:
		return "%.2f PB" % (value / 1.0e15)
	if value >= 1.0e12:
		return "%.2f TB" % (value / 1.0e12)
	if value >= 1.0e9:
		return "%.2f GB" % (value / 1.0e9)
	if value >= 1.0e6:
		return "%.2f MB" % (value / 1.0e6)
	if value >= 1.0e3:
		return "%.2f KB" % (value / 1.0e3)
	return "%d B" % int(round(value))
