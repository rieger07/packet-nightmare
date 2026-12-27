class_name PacketView
extends Node2D

var _kind: GraphState.PacketKind = GraphState.PacketKind.NORMAL
var _core_poly: Polygon2D = null
var _outer_poly: Polygon2D = null
var _halo_poly: Polygon2D = null
var _elapsed: float = 0.0


func setup(packet_data: GraphState.PacketData) -> void:
	_kind = packet_data.kind

	var add_mat: CanvasItemMaterial = CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	if _kind == GraphState.PacketKind.CORRUPTED:
		_halo_poly = Polygon2D.new()
		_halo_poly.polygon = _build_diamond(25.0)
		_halo_poly.color = Color(1.9, 0.18, 0.22, 0.36)
		_halo_poly.material = add_mat
		add_child(_halo_poly)

		_outer_poly = Polygon2D.new()
		_outer_poly.polygon = _build_star(17.0, 6.5, 6)
		_outer_poly.color = Color(2.2, 0.22, 0.26, 0.98)
		add_child(_outer_poly)

		_core_poly = Polygon2D.new()
		_core_poly.polygon = _build_diamond(8.5)
		_core_poly.color = Color(0.55, 0.04, 0.08, 1.0)
		add_child(_core_poly)
		z_index = 3
	elif _kind == GraphState.PacketKind.ANOMALY:
		_halo_poly = Polygon2D.new()
		_halo_poly.polygon = _build_diamond(24.0)
		_halo_poly.color = Color(1.6, 0.3, 1.2, 0.32)
		_halo_poly.material = add_mat
		add_child(_halo_poly)

		_outer_poly = Polygon2D.new()
		_outer_poly.polygon = _build_star(16.5, 7.5, 4)
		_outer_poly.color = Color(2.0, 1.5, 0.25, 0.96)
		add_child(_outer_poly)

		_core_poly = Polygon2D.new()
		_core_poly.polygon = _build_diamond(9.5)
		_core_poly.color = Color(2.2, 0.35, 1.6, 1.0)
		add_child(_core_poly)
		z_index = 2
	else:
		_halo_poly = Polygon2D.new()
		_halo_poly.polygon = _build_diamond(12.5)
		_halo_poly.color = Color(0.25, 1.15, 1.55, 0.30)
		_halo_poly.material = add_mat
		add_child(_halo_poly)

		_core_poly = Polygon2D.new()
		_core_poly.polygon = _build_diamond(7.0)
		_core_poly.color = Color(0.35, 1.55, 1.95, 1.0)
		add_child(_core_poly)
		z_index = 1


func sync_from_sim(world_pos: Vector2, delta: float) -> void:
	position = world_pos
	_elapsed += delta
	if _kind == GraphState.PacketKind.CORRUPTED:
		var v_pulse: float = 1.0 + 0.22 * sin(_elapsed * 16.0)
		scale = Vector2(v_pulse, v_pulse)
		if _core_poly != null:
			_core_poly.rotation -= delta * 3.8
		if _outer_poly != null:
			_outer_poly.rotation += delta * 4.5
		if _halo_poly != null:
			_halo_poly.rotation -= delta * 2.0
	elif _kind == GraphState.PacketKind.ANOMALY:
		var pulse: float = 1.0 + 0.16 * sin(_elapsed * 11.0)
		scale = Vector2(pulse, pulse)
		if _core_poly != null:
			_core_poly.rotation += delta * 2.8
		if _outer_poly != null:
			_outer_poly.rotation -= delta * 3.6
		if _halo_poly != null:
			_halo_poly.rotation += delta * 1.4


func _build_diamond(radius: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, -radius),
		Vector2(radius, 0.0),
		Vector2(0.0, radius),
		Vector2(-radius, 0.0),
	])


func _build_star(outer_r: float, inner_r: float, points_count: int) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	var total: int = points_count * 2
	for i: int in range(total):
		var angle: float = TAU * float(i) / float(total) - PI * 0.5
		var r: float = outer_r if (i % 2 == 0) else inner_r
		pts.append(Vector2(cos(angle), sin(angle)) * r)
	return pts
