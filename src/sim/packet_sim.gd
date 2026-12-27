class_name PacketSim
extends RefCounted

const OVERHEAT_SPEED_MULTIPLIER: float = 0.35
const WARM_HEAT_THRESHOLD: float = 0.70
const WARM_SPEED_MULTIPLIER: float = 0.85
const BASE_ROUTER_MAX_HEAT: float = 100.0
const RATE_WINDOW_SECONDS: float = 3.0
const AUTO_HARVEST_EFFICIENCY: float = 0.75


class ByteSample extends RefCounted:
	var timestamp: float = 0.0
	var amount: float = 0.0


var state: GraphState = GraphState.new()
var upgrades: Upgrades = Upgrades.new()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events: Array[GraphState.SimEvent] = []
var _byte_samples: Array[ByteSample] = []
var _auto_harvest_timer: float = 0.0


func _init(seed_value: int = 1337) -> void:
	_rng.seed = seed_value


func setup_milestone_1_graph() -> void:
	upgrades.reset()
	state = GraphState.new()
	_events.clear()
	_byte_samples.clear()
	_auto_harvest_timer = 0.0

	var gen: GraphState.GraphNodeData = _add_node(
		"gen_1", GraphState.NodeKind.GENERATOR, "GEN-01", Vector2(150.0, 385.0), 48.0
	)
	_add_node(
		"router_1", GraphState.NodeKind.ROUTER, "RTR-01", Vector2(450.0, 385.0), 54.0
	)
	_add_node(
		"sink_1", GraphState.NodeKind.SINK, "SINK-01", Vector2(750.0, 385.0), 48.0
	)

	var edge_1: GraphState.GraphEdgeData = _add_edge(
		"edge_gen_router", GraphState.EdgeKind.DATA, "gen_1", "router_1", 0.45, 12
	)
	_add_edge(
		"edge_router_sink", GraphState.EdgeKind.DATA, "router_1", "sink_1", 0.45, 12
	)

	var starter: GraphState.PacketData = _create_packet(edge_1.id, GraphState.PacketKind.NORMAL, 0.2)
	state.packets.append(starter)
	_emit_event(
		GraphState.EventKind.PACKET_SPAWNED,
		state.get_packet_world_position(starter),
		gen.id,
		starter.id,
		0.0,
		false
	)


func reset_run(seed_value: int = 1337) -> void:
	_rng.seed = seed_value
	setup_milestone_1_graph()


func step(delta: float) -> void:
	if delta <= 0.0 or state.is_victory:
		return
	var dt: float = minf(delta, 0.1)
	state.elapsed_time += dt

	_cool_routers(dt)
	_apply_coolers(dt)
	_decay_edge_activity(dt)
	_update_generators(dt)
	_advance_packets(dt)
	_update_auto_harvester(dt)
	_recompute_bytes_per_sec()


func set_node_hovered(node_id: String, hovered: bool) -> void:
	var target: GraphState.GraphNodeData = state.get_node(node_id)
	if target != null:
		target.is_hovered = hovered


func clear_hover() -> void:
	for item: GraphState.GraphNodeData in state.nodes:
		item.is_hovered = false


func set_pointer_position(world_pos: Vector2) -> void:
	for item: GraphState.GraphNodeData in state.nodes:
		var hover_radius: float = item.radius + 12.0
		item.is_hovered = world_pos.distance_to(item.position) <= hover_radius


func try_click_at(world_pos: Vector2) -> float:
	if state.is_victory:
		return 0.0
	var best_index: int = -1
	var best_distance: float = INF
	for i: int in range(state.packets.size()):
		var pkt: GraphState.PacketData = state.packets[i]
		if pkt.kind != GraphState.PacketKind.ANOMALY:
			continue
		var pkt_pos: Vector2 = state.get_packet_world_position(pkt)
		var dist: float = world_pos.distance_to(pkt_pos)
		if dist <= pkt.hit_radius and dist < best_distance:
			best_distance = dist
			best_index = i

	if best_index < 0:
		return 0.0

	return _harvest_anomaly_at_index(best_index, 1.0)


func try_purchase_upgrade(upgrade_id: String) -> bool:
	if state.is_victory:
		return false
	if not upgrades.can_purchase(upgrade_id, state.total_bytes):
		return false

	var cost: float = upgrades.get_next_cost(upgrade_id)
	state.total_bytes = maxf(0.0, state.total_bytes - cost)
	upgrades.apply_purchase(upgrade_id)
	state.total_upgrades_purchased += 1

	_sync_router_max_heat()
	_apply_upgrade_side_effects(upgrade_id)

	var anchor_pos: Vector2 = Vector2(450.0, 385.0)
	_emit_event(
		GraphState.EventKind.UPGRADE_PURCHASED,
		anchor_pos,
		upgrade_id,
		0,
		cost,
		false
	)
	return true


func consume_events() -> Array[GraphState.SimEvent]:
	var copy: Array[GraphState.SimEvent] = _events.duplicate()
	_events.clear()
	return copy


func _harvest_anomaly_at_index(index: int, efficiency: float) -> float:
	var clicked: GraphState.PacketData = state.packets[index]
	var clicked_pos: Vector2 = state.get_packet_world_position(clicked)
	var burst_bytes: float = clicked.base_bytes * upgrades.get_anomaly_burst_multiplier() * efficiency

	state.total_bytes += burst_bytes
	state.total_anomalies_clicked += 1
	_record_byte_sample(burst_bytes)
	state.packets.remove_at(index)

	_emit_event(
		GraphState.EventKind.ANOMALY_CLICKED,
		clicked_pos,
		"",
		clicked.id,
		burst_bytes,
		true
	)
	return burst_bytes


func _sync_router_max_heat() -> void:
	var new_max_heat: float = BASE_ROUTER_MAX_HEAT + upgrades.get_router_max_heat_bonus()
	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind == GraphState.NodeKind.ROUTER:
			item.max_heat = new_max_heat
			if item.heat > item.max_heat:
				item.heat = item.max_heat
			item.overheat_recover_threshold = item.max_heat * 0.55


func _apply_upgrade_side_effects(upgrade_id: String) -> void:
	match upgrade_id:
		"deploy_cooler_1":
			if state.get_node("cooler_1") == null:
				var clr1: GraphState.GraphNodeData = _add_node(
					"cooler_1", GraphState.NodeKind.COOLER, "CLR-01", Vector2(450.0, 200.0), 44.0
				)
				_add_edge("edge_cooler1_router1", GraphState.EdgeKind.COOLING, "cooler_1", "router_1", 0.45, 0)
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, clr1.position, clr1.id, 0, 0.0, false)
		"deploy_gen_2":
			if state.get_node("gen_2") == null:
				var gen2: GraphState.GraphNodeData = _add_node(
					"gen_2", GraphState.NodeKind.GENERATOR, "GEN-02", Vector2(150.0, 205.0), 46.0
				)
				_add_edge("edge_gen2_router1", GraphState.EdgeKind.DATA, "gen_2", "router_1", 0.45, 12)
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, gen2.position, gen2.id, 0, 0.0, false)
		"deploy_router_2":
			if state.get_node("router_2") == null:
				var rtr2: GraphState.GraphNodeData = _add_node(
					"router_2", GraphState.NodeKind.ROUTER, "RTR-02", Vector2(450.0, 560.0), 52.0
				)
				rtr2.max_heat = BASE_ROUTER_MAX_HEAT + upgrades.get_router_max_heat_bonus()
				rtr2.overheat_recover_threshold = rtr2.max_heat * 0.55
				_add_edge("edge_gen1_router2", GraphState.EdgeKind.DATA, "gen_1", "router_2", 0.45, 12)
				_add_edge("edge_router2_sink1", GraphState.EdgeKind.DATA, "router_2", "sink_1", 0.45, 12)
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, rtr2.position, rtr2.id, 0, 0.0, false)
		"deploy_cooler_2":
			if state.get_node("cooler_2") == null:
				var clr2: GraphState.GraphNodeData = _add_node(
					"cooler_2", GraphState.NodeKind.COOLER, "CLR-02", Vector2(215.0, 565.0), 44.0
				)
				_add_edge("edge_cooler2_router2", GraphState.EdgeKind.COOLING, "cooler_2", "router_2", 0.45, 0)
				_add_edge("edge_cooler2_router1", GraphState.EdgeKind.COOLING, "cooler_2", "router_1", 0.45, 0)
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, clr2.position, clr2.id, 0, 0.0, false)
		"system_singularity":
			state.is_victory = true
			state.victory_time = state.elapsed_time
			_emit_event(
				GraphState.EventKind.SINGULARITY_REACHED,
				Vector2(450.0, 385.0),
				"system_singularity",
				0,
				state.total_bytes,
				true
			)


func _cool_routers(dt: float) -> void:
	var passive_mult: float = upgrades.get_passive_cool_multiplier()
	var hover_mult: float = upgrades.get_hover_cool_multiplier()
	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind != GraphState.NodeKind.ROUTER:
			continue
		var rate: float = item.passive_cool_rate * passive_mult
		if item.is_hovered:
			rate += item.hover_cool_bonus * hover_mult
		_apply_heat_drain(item, rate * dt)


func _apply_coolers(dt: float) -> void:
	var cooler_mult: float = upgrades.get_cooler_power_multiplier()
	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind != GraphState.NodeKind.COOLER:
			continue
		var cooling_edges: Array[GraphState.GraphEdgeData] = state.get_outgoing_cooling_edges(item.id)
		var heated_edges: Array[GraphState.GraphEdgeData] = []
		var heated_routers: Array[GraphState.GraphNodeData] = []
		for edge: GraphState.GraphEdgeData in cooling_edges:
			var target: GraphState.GraphNodeData = state.get_node(edge.to_node_id)
			if target != null and target.kind == GraphState.NodeKind.ROUTER and target.heat > 0.0:
				heated_edges.append(edge)
				heated_routers.append(target)

		if heated_routers.is_empty():
			item.cooler_active_output = 0.0
			continue

		var power: float = item.cooler_power
		if item.is_hovered:
			power += item.cooler_hover_bonus
		power *= cooler_mult
		item.cooler_active_output = power

		var per_router: float = power / float(heated_routers.size())
		for i: int in range(heated_routers.size()):
			var router: GraphState.GraphNodeData = heated_routers[i]
			var edge: GraphState.GraphEdgeData = heated_edges[i]
			_apply_heat_drain(router, per_router * dt)
			edge.activity = minf(1.0, edge.activity + dt * (2.2 if item.is_hovered else 1.5))


func _apply_heat_drain(router: GraphState.GraphNodeData, amount: float) -> void:
	if amount <= 0.0:
		return
	var prev_heat: float = router.heat
	router.heat = maxf(0.0, router.heat - amount)
	var vented: float = prev_heat - router.heat
	if vented > 0.0:
		state.total_heat_vented += vented
	if router.is_overheated and router.heat <= router.overheat_recover_threshold:
		router.is_overheated = false
		_emit_event(
			GraphState.EventKind.ROUTER_COOLED,
			router.position,
			router.id,
			0,
			router.heat,
			false
		)


func _decay_edge_activity(dt: float) -> void:
	for edge: GraphState.GraphEdgeData in state.edges:
		edge.activity = maxf(0.0, edge.activity - dt * 1.4)


func _update_generators(dt: float) -> void:
	var spawn_mult: float = upgrades.get_spawn_rate_multiplier()
	var anomaly_bonus: float = upgrades.get_anomaly_chance_bonus()
	var pity_reduction: int = upgrades.get_anomaly_pity_reduction()

	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind != GraphState.NodeKind.GENERATOR:
			continue
		var outgoing: Array[GraphState.GraphEdgeData] = state.get_outgoing_data_edges(item.id)
		if outgoing.is_empty():
			continue

		var backpressure: float = _compute_generator_backpressure(outgoing)
		item.spawn_accumulator += item.spawn_rate * spawn_mult * backpressure * dt

		while item.spawn_accumulator >= 1.0:
			item.spawn_accumulator -= 1.0
			var out_edge: GraphState.GraphEdgeData = _choose_generator_edge(item, outgoing)
			if out_edge == null:
				continue

			var effective_pity: int = maxi(2, item.anomaly_pity_limit - pity_reduction)
			var effective_chance: float = minf(0.65, item.anomaly_chance + anomaly_bonus)
			var pkt_kind: GraphState.PacketKind = GraphState.PacketKind.NORMAL
			if item.packets_since_anomaly >= effective_pity or _rng.randf() < effective_chance:
				pkt_kind = GraphState.PacketKind.ANOMALY
				item.packets_since_anomaly = 0
			else:
				item.packets_since_anomaly += 1

			var pkt: GraphState.PacketData = _create_packet(out_edge.id, pkt_kind, 0.0)
			state.packets.append(pkt)
			_emit_event(
				GraphState.EventKind.PACKET_SPAWNED,
				item.position,
				item.id,
				pkt.id,
				0.0,
				pkt_kind == GraphState.PacketKind.ANOMALY
			)


func _compute_generator_backpressure(outgoing: Array[GraphState.GraphEdgeData]) -> float:
	var all_overheated: bool = true
	for edge: GraphState.GraphEdgeData in outgoing:
		var target: GraphState.GraphNodeData = state.get_node(edge.to_node_id)
		if target == null or not target.is_overheated:
			all_overheated = false
			break
	if all_overheated:
		return OVERHEAT_SPEED_MULTIPLIER
	return 1.0


func _choose_generator_edge(
	generator: GraphState.GraphNodeData,
	outgoing: Array[GraphState.GraphEdgeData]
) -> GraphState.GraphEdgeData:
	var count: int = outgoing.size()
	var start_idx: int = generator.next_edge_index % count
	var best_edge: GraphState.GraphEdgeData = null
	var best_score: float = INF
	var best_idx: int = start_idx

	for offset: int in range(count):
		var idx: int = (start_idx + offset) % count
		var edge: GraphState.GraphEdgeData = outgoing[idx]
		if state.count_packets_on_edge(edge.id) >= edge.max_packets:
			continue
		var target: GraphState.GraphNodeData = state.get_node(edge.to_node_id)
		var score: float = 0.0
		if target != null and target.kind == GraphState.NodeKind.ROUTER:
			score = target.get_heat_ratio()
			if target.is_overheated:
				score += 10.0
		if score < best_score - 0.001:
			best_score = score
			best_edge = edge
			best_idx = idx

	generator.next_edge_index = (best_idx + 1) % count
	return best_edge


func _advance_packets(dt: float) -> void:
	var global_speed_mult: float = upgrades.get_edge_speed_multiplier()
	var i: int = state.packets.size() - 1
	while i >= 0:
		var pkt: GraphState.PacketData = state.packets[i]
		var edge: GraphState.GraphEdgeData = state.get_edge(pkt.edge_id)
		if edge == null:
			state.packets.remove_at(i)
			i -= 1
			continue

		var from_node: GraphState.GraphNodeData = state.get_node(edge.from_node_id)
		var to_node: GraphState.GraphNodeData = state.get_node(edge.to_node_id)
		var thermal_speed_mult: float = _compute_edge_speed_multiplier(from_node, to_node)

		pkt.progress += edge.base_speed * pkt.speed_multiplier * thermal_speed_mult * global_speed_mult * dt
		edge.activity = minf(1.0, edge.activity + dt * 1.8)

		if pkt.progress >= 1.0 and to_node != null:
			if to_node.kind == GraphState.NodeKind.ROUTER:
				_handle_router_arrival(pkt, to_node)
			elif to_node.kind == GraphState.NodeKind.SINK:
				_handle_sink_arrival(pkt, to_node)
				state.packets.remove_at(i)
		i -= 1


func _update_auto_harvester(dt: float) -> void:
	var interval: float = upgrades.get_auto_harvest_interval()
	if interval <= 0.0:
		return
	_auto_harvest_timer += dt
	if _auto_harvest_timer < interval:
		return

	var target_index: int = -1
	for i: int in range(state.packets.size()):
		if state.packets[i].kind == GraphState.PacketKind.ANOMALY:
			target_index = i
			break

	if target_index >= 0:
		_auto_harvest_timer = 0.0
		_harvest_anomaly_at_index(target_index, AUTO_HARVEST_EFFICIENCY)


func _compute_edge_speed_multiplier(
	from_node: GraphState.GraphNodeData,
	to_node: GraphState.GraphNodeData
) -> float:
	if (from_node != null and from_node.is_overheated) or (to_node != null and to_node.is_overheated):
		return OVERHEAT_SPEED_MULTIPLIER
	if from_node != null and from_node.kind == GraphState.NodeKind.ROUTER and from_node.get_heat_ratio() >= WARM_HEAT_THRESHOLD:
		return WARM_SPEED_MULTIPLIER
	if to_node != null and to_node.kind == GraphState.NodeKind.ROUTER and to_node.get_heat_ratio() >= WARM_HEAT_THRESHOLD:
		return WARM_SPEED_MULTIPLIER
	return 1.0


func _handle_router_arrival(pkt: GraphState.PacketData, router: GraphState.GraphNodeData) -> void:
	var heat_gain: float = router.heat_per_packet * upgrades.get_heat_per_packet_multiplier()
	router.heat = minf(router.max_heat, router.heat + heat_gain)
	router.packets_routed += 1

	if not router.is_overheated and router.heat >= router.max_heat:
		router.is_overheated = true
		state.overheat_count += 1
		_emit_event(
			GraphState.EventKind.ROUTER_OVERHEATED,
			router.position,
			router.id,
			pkt.id,
			router.heat,
			false
		)

	var outgoing: Array[GraphState.GraphEdgeData] = state.get_outgoing_data_edges(router.id)
	if not outgoing.is_empty():
		var next_edge: GraphState.GraphEdgeData = outgoing[0]
		pkt.edge_id = next_edge.id
		pkt.progress = 0.0
		_emit_event(
			GraphState.EventKind.PACKET_ROUTED,
			router.position,
			router.id,
			pkt.id,
			router.heat,
			pkt.kind == GraphState.PacketKind.ANOMALY
		)


func _handle_sink_arrival(pkt: GraphState.PacketData, sink: GraphState.GraphNodeData) -> void:
	var delivered_bytes: float = pkt.base_bytes * pkt.value_multiplier * upgrades.get_packet_value_multiplier()
	state.total_bytes += delivered_bytes
	state.total_packets_delivered += 1
	sink.packets_received += 1
	sink.total_bytes_delivered += delivered_bytes
	_record_byte_sample(delivered_bytes)

	_emit_event(
		GraphState.EventKind.PACKET_DELIVERED,
		sink.position,
		sink.id,
		pkt.id,
		delivered_bytes,
		pkt.value_multiplier > 1.5
	)


func _create_packet(edge_id: String, pkt_kind: GraphState.PacketKind, start_progress: float) -> GraphState.PacketData:
	var pkt: GraphState.PacketData = GraphState.PacketData.new()
	pkt.id = state.next_packet_id
	state.next_packet_id += 1
	pkt.edge_id = edge_id
	pkt.progress = start_progress
	pkt.kind = pkt_kind
	pkt.base_bytes = 10.0

	var double_chance: float = upgrades.get_double_payload_chance()
	if double_chance > 0.0 and _rng.randf() < double_chance:
		pkt.value_multiplier = 2.0
	else:
		pkt.value_multiplier = 1.0

	if pkt_kind == GraphState.PacketKind.ANOMALY:
		pkt.speed_multiplier = upgrades.get_anomaly_speed_multiplier()
		pkt.hit_radius = 28.0 + upgrades.get_anomaly_hit_radius_bonus()
	else:
		pkt.speed_multiplier = 1.0
		pkt.hit_radius = 28.0
	return pkt


func _add_node(
	id: String,
	kind: GraphState.NodeKind,
	label: String,
	pos: Vector2,
	radius: float
) -> GraphState.GraphNodeData:
	var node: GraphState.GraphNodeData = GraphState.GraphNodeData.new()
	node.id = id
	node.kind = kind
	node.label = label
	node.position = pos
	node.radius = radius
	state.nodes.append(node)
	return node


func _add_edge(
	id: String,
	kind: GraphState.EdgeKind,
	from_id: String,
	to_id: String,
	base_speed: float,
	max_packets: int
) -> GraphState.GraphEdgeData:
	var edge: GraphState.GraphEdgeData = GraphState.GraphEdgeData.new()
	edge.id = id
	edge.kind = kind
	edge.from_node_id = from_id
	edge.to_node_id = to_id
	edge.base_speed = base_speed
	edge.max_packets = max_packets
	state.edges.append(edge)
	return edge


func _record_byte_sample(amount: float) -> void:
	var sample: ByteSample = ByteSample.new()
	sample.timestamp = state.elapsed_time
	sample.amount = amount
	_byte_samples.append(sample)


func _recompute_bytes_per_sec() -> void:
	var cutoff: float = state.elapsed_time - RATE_WINDOW_SECONDS
	var i: int = _byte_samples.size() - 1
	var total: float = 0.0
	while i >= 0:
		var sample: ByteSample = _byte_samples[i]
		if sample.timestamp < cutoff:
			_byte_samples.remove_at(i)
		else:
			total += sample.amount
		i -= 1
	var denom: float = clampf(state.elapsed_time, 0.25, RATE_WINDOW_SECONDS)
	state.current_bytes_per_sec = total / denom
	if state.current_bytes_per_sec > state.peak_bytes_per_sec:
		state.peak_bytes_per_sec = state.current_bytes_per_sec


func _emit_event(
	kind: GraphState.EventKind,
	pos: Vector2,
	node_id: String,
	packet_id: int,
	amount: float,
	is_burst: bool
) -> void:
	var ev: GraphState.SimEvent = GraphState.SimEvent.new()
	ev.kind = kind
	ev.position = pos
	ev.node_id = node_id
	ev.packet_id = packet_id
	ev.amount = amount
	ev.is_burst = is_burst
	_events.append(ev)
