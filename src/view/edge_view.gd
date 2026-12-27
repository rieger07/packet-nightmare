class_name EdgeView
extends Node2D

var _edge_kind: GraphState.EdgeKind = GraphState.EdgeKind.DATA
var _from_pos: Vector2 = Vector2.ZERO
var _to_pos: Vector2 = Vector2.ZERO
var _glow_line: Line2D = null
var _core_line: Line2D = null
var _elapsed: float = 0.0
var _activity: float = 0.0
var _chevron_color: Color = Color(0.25, 1.15, 1.4, 0.55)


func _init() -> void:
	_glow_line = Line2D.new()
	_glow_line.width = 16.0
	_glow_line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_glow_line.end_cap_mode = Line2D.LINE_CAP_ROUND
	_glow_line.joint_mode = Line2D.LINE_JOINT_ROUND
	var add_mat: CanvasItemMaterial = CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow_line.material = add_mat
	add_child(_glow_line)

	_core_line = Line2D.new()
	_core_line.width = 3.5
	_core_line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	_core_line.end_cap_mode = Line2D.LINE_CAP_ROUND
	_core_line.joint_mode = Line2D.LINE_JOINT_ROUND
	add_child(_core_line)


func setup(edge_data: GraphState.GraphEdgeData, from_pos: Vector2, to_pos: Vector2) -> void:
	_edge_kind = edge_data.kind
	_from_pos = from_pos
	_to_pos = to_pos
	var pts: PackedVector2Array = PackedVector2Array([from_pos, to_pos])
	_glow_line.points = pts
	_core_line.points = pts
	queue_redraw()


func sync_from_sim(
	edge_data: GraphState.GraphEdgeData,
	router_overheated: bool,
	router_heat_ratio: float,
	elapsed: float
) -> void:
	_elapsed = elapsed
	_activity = edge_data.activity

	var base_color: Color = Color(0.20, 1.20, 1.55, 0.92)
	if _edge_kind == GraphState.EdgeKind.COOLING:
		var cryo_pulse: float = 0.85 + 0.15 * sin(elapsed * (6.0 + _activity * 8.0))
		base_color = Color(0.20, 1.35, 2.0, 0.92) * cryo_pulse
		base_color.a = 0.95
	elif _edge_kind == GraphState.EdgeKind.DEFENSE:
		var def_pulse: float = 0.82 + 0.18 * sin(elapsed * (7.0 + _activity * 10.0))
		base_color = Color(1.60, 0.68, 0.22, 0.94) * def_pulse
		base_color.a = 0.96
	else:
		var warm_core: Color = Color(1.55, 0.90, 0.20, 0.96)
		var hot_core: Color = Color(1.85, 0.28, 0.35, 1.0)
		if router_overheated:
			var pulse: float = 0.8 + 0.2 * sin(elapsed * 12.0)
			base_color = hot_core * pulse
			base_color.a = 1.0
		elif router_heat_ratio > 0.45:
			var t: float = clampf((router_heat_ratio - 0.45) / 0.55, 0.0, 1.0)
			base_color = base_color.lerp(warm_core, t)

	var energy: float = 0.72 + _activity * 0.55
	var core_col: Color = Color(
		base_color.r * energy,
		base_color.g * energy,
		base_color.b * energy,
		0.95
	)
	var glow_col: Color = Color(
		base_color.r * (0.28 + _activity * 0.40),
		base_color.g * (0.28 + _activity * 0.40),
		base_color.b * (0.28 + _activity * 0.40),
		0.30 + _activity * 0.30
	)

	_core_line.default_color = core_col
	_core_line.width = (2.8 if _edge_kind == GraphState.EdgeKind.COOLING else 3.2) + _activity * 1.4
	_glow_line.default_color = glow_col
	_glow_line.width = 14.0 + _activity * 10.0
	_chevron_color = Color(
		base_color.r * 1.08,
		base_color.g * 1.08,
		base_color.b * 1.08,
		0.45 + _activity * 0.42
	)
	queue_redraw()


func _draw() -> void:
	var dir: Vector2 = _to_pos - _from_pos
	var length: float = dir.length()
	if length <= 1.0:
		return
	var forward: Vector2 = dir / length
	var perp: Vector2 = Vector2(-forward.y, forward.x)
	var chevron_count: int = 3 if (_edge_kind == GraphState.EdgeKind.COOLING or _edge_kind == GraphState.EdgeKind.DEFENSE) else 4
	var speed: float = (0.48 + _activity * 0.55) if (_edge_kind == GraphState.EdgeKind.COOLING or _edge_kind == GraphState.EdgeKind.DEFENSE) else 0.38
	for i: int in range(chevron_count):
		var t: float = fmod(float(i) / float(chevron_count) + _elapsed * speed, 1.0)
		if t < 0.16 or t > 0.84:
			continue
		var center: Vector2 = _from_pos.lerp(_to_pos, t)
		var tip: Vector2 = center + forward * 6.5
		var wing_a: Vector2 = center - forward * 5.0 + perp * 7.0
		var wing_b: Vector2 = center - forward * 5.0 - perp * 7.0
		draw_line(wing_a, tip, _chevron_color, 2.0, true)
		draw_line(wing_b, tip, _chevron_color, 2.0, true)
