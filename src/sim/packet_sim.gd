class_name PacketSim
extends RefCounted

const OVERHEAT_SPEED_MULTIPLIER: float = 0.35
const WARM_HEAT_THRESHOLD: float = 0.70
const WARM_SPEED_MULTIPLIER: float = 0.85
const BASE_ROUTER_MAX_HEAT: float = 100.0
const RATE_WINDOW_SECONDS: float = 3.0
const ACT2_UNLOCK_BPS: float = 1.0e9
const CORRUPTED_PACKET_CHANCE: float = 0.09
const VIRUS_THROTTLE_DURATION: float = 5.0
const VIRUS_THROTTLE_MULTIPLIER: float = 0.50
const MAGNET_RADIUS_BONUS: float = 24.0
const RECLAMATION_MULTIPLIER: float = 10.0
const ACT3_UNLOCK_BPS: float = 50.0e9
const HIJACK_SIPHON_MULTIPLIER: float = 0.65
const HIJACK_HEAT_PER_SEC: float = 24.0
const HIJACK_INTERVAL: float = 18.0
const OVERCLOCK_DURATION: float = 6.0
const OVERCLOCK_MULTIPLIER: float = 2.5
const SWARM_COOLDOWN: float = 38.0
const SWARM_WARNING_DURATION: float = 3.0
const SWARM_ACTIVE_DURATION: float = 5.0
const SWARM_SPAWN_BOOST: float = 1.45
const SWARM_VIRUS_CHANCE: float = 0.34
const SWARM_BOUNTY_SECONDS: float = 15.0
const CAPACITOR_HEAT_THRESHOLD: float = 0.90
const CAPACITOR_DUMP_FRACTION: float = 0.50
const CAPACITOR_COOLDOWN: float = 10.0


class ByteSample extends RefCounted:
	var timestamp: float = 0.0
	var amount: float = 0.0


var state: GraphState = GraphState.new()
var upgrades: Upgrades = Upgrades.new()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events: Array[GraphState.SimEvent] = []
var _byte_samples: Array[ByteSample] = []
var _pointer_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _has_pointer: bool = false


func _init(seed_value: int = 1337) -> void:
	_rng.seed = seed_value


func setup_milestone_1_graph() -> void:
	upgrades.reset()
	state = GraphState.new()
	_events.clear()
	_byte_samples.clear()
	_pointer_pos = Vector2(-9999.0, -9999.0)
	_has_pointer = false

	var gen: GraphState.GraphNodeData = _add_node(
		"gen_1", GraphState.NodeKind.GENERATOR, "GEN-01", Vector2(130.0, 305.0), 46.0
	)
	_add_node(
		"router_1", GraphState.NodeKind.ROUTER, "RTR-01", Vector2(380.0, 305.0), 50.0
	)
	_add_node(
		"sink_1", GraphState.NodeKind.SINK, "SINK-01", Vector2(795.0, 395.0), 48.0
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
	if state.virus_throttle_timer > 0.0:
		state.virus_throttle_timer = maxf(0.0, state.virus_throttle_timer - dt)
	if state.overclock_timer > 0.0:
		state.overclock_timer = maxf(0.0, state.overclock_timer - dt)

	_cool_routers(dt)
	_apply_coolers(dt)
	_decay_edge_activity(dt)
	_update_generators(dt)
	_advance_packets(dt)
	_update_act3_threats(dt)
	_update_thermal_capacitor(dt)
	_update_auto_sniffer()
	if _has_pointer and upgrades.has_cursor_magnet():
		_collect_magnet_anomalies_at(_pointer_pos)
	_recompute_bytes_per_sec()


func get_hijacked_node() -> GraphState.GraphNodeData:
	for item: GraphState.GraphNodeData in state.nodes:
		if item.hijack_hp > 0:
			return item
	return null


func get_active_throughput_multiplier() -> float:
	var mult: float = 1.0
	if state.virus_throttle_timer > 0.0:
		mult *= VIRUS_THROTTLE_MULTIPLIER
	if get_hijacked_node() != null:
		mult *= HIJACK_SIPHON_MULTIPLIER
	if state.overclock_timer > 0.0:
		mult *= OVERCLOCK_MULTIPLIER
	return mult


func set_node_hovered(node_id: String, hovered: bool) -> void:
	var target: GraphState.GraphNodeData = state.get_node(node_id)
	if target != null:
		target.is_hovered = hovered


func clear_hover() -> void:
	_has_pointer = false
	for item: GraphState.GraphNodeData in state.nodes:
		item.is_hovered = false


func set_pointer_position(world_pos: Vector2) -> void:
	_pointer_pos = world_pos
	_has_pointer = true
	for item: GraphState.GraphNodeData in state.nodes:
		var hover_radius: float = item.radius + 12.0
		item.is_hovered = world_pos.distance_to(item.position) <= hover_radius
	if upgrades.has_cursor_magnet():
		_collect_magnet_anomalies_at(world_pos)


func try_click_at(world_pos: Vector2) -> float:
	if state.is_victory:
		return 0.0
	var best_index: int = -1
	var best_is_virus: bool = false
	var best_distance: float = INF
	for i: int in range(state.packets.size()):
		var pkt: GraphState.PacketData = state.packets[i]
		if pkt.kind != GraphState.PacketKind.ANOMALY and pkt.kind != GraphState.PacketKind.CORRUPTED:
			continue
		var pkt_pos: Vector2 = state.get_packet_world_position(pkt)
		var dist: float = world_pos.distance_to(pkt_pos)
		if dist > pkt.hit_radius:
			continue
		var is_virus: bool = pkt.kind == GraphState.PacketKind.CORRUPTED
		if best_index < 0:
			best_index = i
			best_is_virus = is_virus
			best_distance = dist
		elif is_virus and not best_is_virus:
			best_index = i
			best_is_virus = true
			best_distance = dist
		elif is_virus == best_is_virus and dist < best_distance:
			best_index = i
			best_distance = dist

	if best_is_virus and best_index >= 0:
		return _purge_virus_at_index(best_index, false)

	var hijacked_target: GraphState.GraphNodeData = null
	var best_node_dist: float = INF
	for item: GraphState.GraphNodeData in state.nodes:
		if item.hijack_hp <= 0:
			continue
		var d: float = world_pos.distance_to(item.position)
		if d <= item.radius + 16.0 and d < best_node_dist:
			hijacked_target = item
			best_node_dist = d
	if hijacked_target != null:
		_hit_hijacked_node(hijacked_target)
		return 0.0

	if best_index < 0:
		return 0.0

	return _harvest_anomaly_at_index(best_index, 1.0, "manual")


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


func to_dict() -> Dictionary:
	var node_heats: Dictionary = {}
	var sink_bytes: float = 0.0
	var sink_packets: int = 0
	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind == GraphState.NodeKind.ROUTER or item.kind == GraphState.NodeKind.FIREWALL or item.kind == GraphState.NodeKind.SANDBOX:
			node_heats[item.id] = {
				"heat": item.heat,
				"overheated": item.is_overheated,
				"hijack_hp": item.hijack_hp,
				"capacitor_cooldown": item.capacitor_cooldown,
			}
		elif item.id == "sink_1":
			sink_bytes = item.total_bytes_delivered
			sink_packets = item.packets_received

	return {
		"version": 2,
		"total_bytes": state.total_bytes,
		"peak_bytes_per_sec": state.peak_bytes_per_sec,
		"elapsed_time": state.elapsed_time,
		"total_packets_delivered": state.total_packets_delivered,
		"total_anomalies_clicked": state.total_anomalies_clicked,
		"total_anomalies_spawned": state.total_anomalies_spawned,
		"total_anomalies_magnetized": state.total_anomalies_magnetized,
		"total_anomalies_sniffed": state.total_anomalies_sniffed,
		"total_viruses_spawned": state.total_viruses_spawned,
		"total_viruses_purged": state.total_viruses_purged,
		"total_viruses_leaked": state.total_viruses_leaked,
		"total_firewall_blocks": state.total_firewall_blocks,
		"total_heat_vented": state.total_heat_vented,
		"total_upgrades_purchased": state.total_upgrades_purchased,
		"overheat_count": state.overheat_count,
		"act2_unlocked": state.act2_unlocked,
		"act2_unlock_time": state.act2_unlock_time,
		"virus_throttle_timer": state.virus_throttle_timer,
		"act3_unlocked": state.act3_unlocked,
		"act3_unlock_time": state.act3_unlock_time,
		"overclock_timer": state.overclock_timer,
		"hijack_spawn_timer": state.hijack_spawn_timer,
		"swarm_cooldown_timer": state.swarm_cooldown_timer,
		"swarm_warning_timer": state.swarm_warning_timer,
		"swarm_active_timer": state.swarm_active_timer,
		"swarm_breached_this_wave": state.swarm_breached_this_wave,
		"total_agents_spawned": state.total_agents_spawned,
		"total_agents_evicted": state.total_agents_evicted,
		"total_agents_trapped": state.total_agents_trapped,
		"total_swarms_started": state.total_swarms_started,
		"total_swarms_survived": state.total_swarms_survived,
		"total_capacitor_dumps": state.total_capacitor_dumps,
		"total_bounties_earned": state.total_bounties_earned,
		"is_victory": state.is_victory,
		"victory_time": state.victory_time,
		"sink_bytes_delivered": sink_bytes,
		"sink_packets_received": sink_packets,
		"node_heats": node_heats,
		"upgrades": upgrades.to_dict(),
	}


func from_dict(data: Dictionary) -> bool:
	if not data.has("upgrades") or not data.has("total_bytes"):
		return false
	var raw_upgrades: Variant = data["upgrades"]
	if not (raw_upgrades is Dictionary):
		return false

	setup_milestone_1_graph()
	upgrades.from_dict(raw_upgrades as Dictionary)

	var topo_order: Array[String] = [
		"deploy_cooler_1",
		"deploy_gen_2",
		"deploy_router_2",
		"deploy_cooler_2",
		"deploy_firewall",
		"deploy_sandbox",
	]
	for upg_id: String in topo_order:
		if upgrades.get_level(upg_id) > 0:
			_apply_upgrade_side_effects(upg_id)

	_sync_router_max_heat()
	_events.clear()

	state.total_bytes = maxf(0.0, float(data.get("total_bytes", 0.0)))
	state.peak_bytes_per_sec = maxf(0.0, float(data.get("peak_bytes_per_sec", 0.0)))
	state.elapsed_time = maxf(0.0, float(data.get("elapsed_time", 0.0)))
	state.total_packets_delivered = maxi(0, int(data.get("total_packets_delivered", 0)))
	state.total_anomalies_clicked = maxi(0, int(data.get("total_anomalies_clicked", 0)))
	state.total_anomalies_spawned = maxi(0, int(data.get("total_anomalies_spawned", 0)))
	state.total_anomalies_magnetized = maxi(0, int(data.get("total_anomalies_magnetized", 0)))
	state.total_anomalies_sniffed = maxi(0, int(data.get("total_anomalies_sniffed", 0)))
	state.total_viruses_spawned = maxi(0, int(data.get("total_viruses_spawned", 0)))
	state.total_viruses_purged = maxi(0, int(data.get("total_viruses_purged", 0)))
	state.total_viruses_leaked = maxi(0, int(data.get("total_viruses_leaked", 0)))
	state.total_firewall_blocks = maxi(0, int(data.get("total_firewall_blocks", 0)))
	state.total_heat_vented = maxf(0.0, float(data.get("total_heat_vented", 0.0)))
	state.total_upgrades_purchased = maxi(0, int(data.get("total_upgrades_purchased", 0)))
	state.overheat_count = maxi(0, int(data.get("overheat_count", 0)))
	state.act2_unlocked = bool(data.get("act2_unlocked", false))
	upgrades.set_act2_unlocked(state.act2_unlocked)
	state.act2_unlock_time = float(data.get("act2_unlock_time", -1.0))
	state.virus_throttle_timer = maxf(0.0, float(data.get("virus_throttle_timer", 0.0)))
	state.act3_unlocked = bool(data.get("act3_unlocked", false))
	upgrades.set_act3_unlocked(state.act3_unlocked)
	state.act3_unlock_time = float(data.get("act3_unlock_time", -1.0))
	state.overclock_timer = maxf(0.0, float(data.get("overclock_timer", 0.0)))
	state.hijack_spawn_timer = maxf(0.0, float(data.get("hijack_spawn_timer", 8.0)))
	state.swarm_cooldown_timer = maxf(0.0, float(data.get("swarm_cooldown_timer", 18.0)))
	state.swarm_warning_timer = maxf(0.0, float(data.get("swarm_warning_timer", 0.0)))
	state.swarm_active_timer = maxf(0.0, float(data.get("swarm_active_timer", 0.0)))
	state.swarm_breached_this_wave = bool(data.get("swarm_breached_this_wave", false))
	state.total_agents_spawned = maxi(0, int(data.get("total_agents_spawned", 0)))
	state.total_agents_evicted = maxi(0, int(data.get("total_agents_evicted", 0)))
	state.total_agents_trapped = maxi(0, int(data.get("total_agents_trapped", 0)))
	state.total_swarms_started = maxi(0, int(data.get("total_swarms_started", 0)))
	state.total_swarms_survived = maxi(0, int(data.get("total_swarms_survived", 0)))
	state.total_capacitor_dumps = maxi(0, int(data.get("total_capacitor_dumps", 0)))
	state.total_bounties_earned = maxf(0.0, float(data.get("total_bounties_earned", 0.0)))
	state.is_victory = bool(data.get("is_victory", false))
	state.victory_time = maxf(0.0, float(data.get("victory_time", 0.0)))

	var sink: GraphState.GraphNodeData = state.get_node("sink_1")
	if sink != null:
		sink.total_bytes_delivered = maxf(0.0, float(data.get("sink_bytes_delivered", 0.0)))
		sink.packets_received = maxi(0, int(data.get("sink_packets_received", 0)))

	var raw_heats: Variant = data.get("node_heats", {})
	if raw_heats is Dictionary:
		var heats_dict: Dictionary = raw_heats as Dictionary
		for key: Variant in heats_dict.keys():
			var node_id: String = str(key)
			var target: GraphState.GraphNodeData = state.get_node(node_id)
			var entry: Variant = heats_dict[key]
			if target != null and entry is Dictionary:
				var entry_dict: Dictionary = entry as Dictionary
				target.heat = clampf(float(entry_dict.get("heat", 0.0)), 0.0, target.max_heat)
				target.is_overheated = bool(entry_dict.get("overheated", false))
				target.hijack_hp = clampi(int(entry_dict.get("hijack_hp", 0)), 0, target.hijack_max_hp)
				target.capacitor_cooldown = maxf(0.0, float(entry_dict.get("capacitor_cooldown", 0.0)))

	return true


func _harvest_anomaly_at_index(index: int, efficiency: float, source: String = "manual") -> float:
	var clicked: GraphState.PacketData = state.packets[index]
	var clicked_pos: Vector2 = state.get_packet_world_position(clicked)
	var burst_bytes: float = (
		clicked.base_bytes
		* clicked.value_multiplier
		* upgrades.get_packet_value_multiplier()
		* upgrades.get_anomaly_burst_multiplier()
		* efficiency
		* get_active_throughput_multiplier()
	)

	state.total_bytes += burst_bytes
	state.total_anomalies_clicked += 1
	_record_byte_sample(burst_bytes)
	state.packets.remove_at(index)

	_emit_event(
		GraphState.EventKind.ANOMALY_CLICKED,
		clicked_pos,
		source,
		clicked.id,
		burst_bytes,
		true
	)
	return burst_bytes


func _purge_virus_at_index(index: int, by_firewall: bool) -> float:
	var pkt: GraphState.PacketData = state.packets[index]
	var pkt_pos: Vector2 = state.get_packet_world_position(pkt)
	state.packets.remove_at(index)
	state.total_viruses_purged += 1

	var reclaimed: float = 0.0
	var is_reclaimed: bool = false
	if upgrades.has_packet_reclamation():
		reclaimed = (
			pkt.base_bytes
			* pkt.value_multiplier
			* upgrades.get_packet_value_multiplier()
			* RECLAMATION_MULTIPLIER
			* get_active_throughput_multiplier()
		)
		state.total_bytes += reclaimed
		_record_byte_sample(reclaimed)
		is_reclaimed = true

	_emit_event(
		GraphState.EventKind.VIRUS_PURGED,
		pkt_pos,
		"firewall_1" if by_firewall else "",
		pkt.id,
		reclaimed,
		is_reclaimed
	)
	return reclaimed


func _collect_magnet_anomalies_at(world_pos: Vector2) -> int:
	var collected: int = 0
	var i: int = state.packets.size() - 1
	while i >= 0:
		var pkt: GraphState.PacketData = state.packets[i]
		if pkt.kind == GraphState.PacketKind.ANOMALY:
			var pkt_pos: Vector2 = state.get_packet_world_position(pkt)
			if world_pos.distance_to(pkt_pos) <= pkt.hit_radius + MAGNET_RADIUS_BONUS:
				_harvest_anomaly_at_index(i, 1.0, "magnet")
				state.total_anomalies_magnetized += 1
				collected += 1
		i -= 1
	return collected


func _sync_router_max_heat() -> void:
	var new_max_heat: float = BASE_ROUTER_MAX_HEAT + upgrades.get_router_max_heat_bonus()
	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind == GraphState.NodeKind.ROUTER or item.kind == GraphState.NodeKind.FIREWALL or item.kind == GraphState.NodeKind.SANDBOX:
			item.max_heat = new_max_heat
			if item.heat > item.max_heat:
				item.heat = item.max_heat
			item.overheat_recover_threshold = item.max_heat * 0.55


func _ensure_generator_router_links() -> void:
	var pairs: Array[Array] = [
		["gen_1", "router_1", "edge_gen_router"],
		["gen_1", "router_2", "edge_gen1_router2"],
		["gen_2", "router_1", "edge_gen2_router1"],
		["gen_2", "router_2", "edge_gen2_router2"],
	]
	for p: Array in pairs:
		var g_id: String = str(p[0])
		var r_id: String = str(p[1])
		var e_id: String = str(p[2])
		if state.get_node(g_id) != null and state.get_node(r_id) != null and state.get_edge(e_id) == null:
			_add_edge(e_id, GraphState.EdgeKind.DATA, g_id, r_id, 0.45, 12)


func _ensure_cooler_links() -> void:
	var pairs: Array[Array] = [
		["cooler_1", "router_1", "edge_cooler1_router1"],
		["cooler_1", "firewall_1", "edge_cooler1_firewall1"],
		["cooler_2", "router_2", "edge_cooler2_router2"],
		["cooler_2", "firewall_1", "edge_cooler2_firewall1"],
		["cooler_2", "sandbox_1", "edge_cooler2_sandbox1"],
	]
	for p: Array in pairs:
		var c_id: String = str(p[0])
		var t_id: String = str(p[1])
		var e_id: String = str(p[2])
		if state.get_node(c_id) != null and state.get_node(t_id) != null and state.get_edge(e_id) == null:
			_add_edge(e_id, GraphState.EdgeKind.COOLING, c_id, t_id, 0.45, 0)


func _ensure_sandbox_links() -> void:
	if state.get_node("sandbox_1") == null:
		return
	var target_id: String = "firewall_1" if state.get_node("firewall_1") != null else "sink_1"
	var existing: GraphState.GraphEdgeData = state.get_edge("edge_sandbox_fw")
	if existing != null:
		if existing.to_node_id != target_id:
			existing.to_node_id = target_id
		return
	_add_edge("edge_sandbox_fw", GraphState.EdgeKind.DEFENSE, "sandbox_1", target_id, 0.45, 0)


func _remove_edge_and_migrate_packets(old_id: String, new_id: String) -> void:
	for pkt: GraphState.PacketData in state.packets:
		if pkt.edge_id == old_id:
			pkt.edge_id = new_id
	for idx: int in range(state.edges.size() - 1, -1, -1):
		if state.edges[idx].id == old_id:
			state.edges.remove_at(idx)
			break


func _ensure_router_output_links() -> void:
	var has_fw: bool = state.get_node("firewall_1") != null
	if has_fw:
		if state.get_edge("edge_fw_sink") == null:
			_add_edge("edge_fw_sink", GraphState.EdgeKind.DATA, "firewall_1", "sink_1", 0.85, 24)
		if state.get_node("router_1") != null:
			if state.get_edge("edge_router1_fw") == null:
				_add_edge("edge_router1_fw", GraphState.EdgeKind.DATA, "router_1", "firewall_1", 0.72, 14)
			if state.get_edge("edge_router_sink") != null:
				_remove_edge_and_migrate_packets("edge_router_sink", "edge_router1_fw")
		if state.get_node("router_2") != null:
			if state.get_edge("edge_router2_fw") == null:
				_add_edge("edge_router2_fw", GraphState.EdgeKind.DATA, "router_2", "firewall_1", 0.72, 14)
			if state.get_edge("edge_router2_sink1") != null:
				_remove_edge_and_migrate_packets("edge_router2_sink1", "edge_router2_fw")
	else:
		if state.get_node("router_1") != null and state.get_edge("edge_router_sink") == null:
			_add_edge("edge_router_sink", GraphState.EdgeKind.DATA, "router_1", "sink_1", 0.45, 12)
		if state.get_node("router_2") != null and state.get_edge("edge_router2_sink1") == null:
			_add_edge("edge_router2_sink1", GraphState.EdgeKind.DATA, "router_2", "sink_1", 0.45, 12)


func _apply_upgrade_side_effects(upgrade_id: String) -> void:
	match upgrade_id:
		"deploy_cooler_1":
			if state.get_node("cooler_1") == null:
				var clr1: GraphState.GraphNodeData = _add_node(
					"cooler_1", GraphState.NodeKind.COOLER, "CLR-01", Vector2(500.0, 180.0), 42.0
				)
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, clr1.position, clr1.id, 0, 0.0, false)
			_ensure_cooler_links()
		"deploy_gen_2":
			if state.get_node("gen_2") == null:
				var gen2: GraphState.GraphNodeData = _add_node(
					"gen_2", GraphState.NodeKind.GENERATOR, "GEN-02", Vector2(130.0, 485.0), 46.0
				)
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, gen2.position, gen2.id, 0, 0.0, false)
			_ensure_generator_router_links()
		"deploy_router_2":
			if state.get_node("router_2") == null:
				var rtr2: GraphState.GraphNodeData = _add_node(
					"router_2", GraphState.NodeKind.ROUTER, "RTR-02", Vector2(380.0, 485.0), 50.0
				)
				rtr2.max_heat = BASE_ROUTER_MAX_HEAT + upgrades.get_router_max_heat_bonus()
				rtr2.overheat_recover_threshold = rtr2.max_heat * 0.55
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, rtr2.position, rtr2.id, 0, 0.0, false)
			_ensure_generator_router_links()
			_ensure_router_output_links()
			_ensure_cooler_links()
		"deploy_cooler_2":
			if state.get_node("cooler_2") == null:
				var clr2: GraphState.GraphNodeData = _add_node(
					"cooler_2", GraphState.NodeKind.COOLER, "CLR-02", Vector2(500.0, 600.0), 42.0
				)
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, clr2.position, clr2.id, 0, 0.0, false)
			_ensure_cooler_links()
		"deploy_firewall":
			if state.get_node("firewall_1") == null:
				var fw1: GraphState.GraphNodeData = _add_node(
					"firewall_1", GraphState.NodeKind.FIREWALL, "FW-01", Vector2(610.0, 395.0), 46.0
				)
				fw1.max_heat = BASE_ROUTER_MAX_HEAT + upgrades.get_router_max_heat_bonus()
				fw1.overheat_recover_threshold = fw1.max_heat * 0.55
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, fw1.position, fw1.id, 0, 0.0, false)
			_ensure_router_output_links()
			_ensure_cooler_links()
			_ensure_sandbox_links()
		"deploy_sandbox":
			if state.get_node("sandbox_1") == null:
				var sbx: GraphState.GraphNodeData = _add_node(
					"sandbox_1", GraphState.NodeKind.SANDBOX, "SBX-01", Vector2(710.0, 565.0), 44.0
				)
				sbx.max_heat = BASE_ROUTER_MAX_HEAT + upgrades.get_router_max_heat_bonus()
				sbx.overheat_recover_threshold = sbx.max_heat * 0.55
				_emit_event(GraphState.EventKind.NODE_UNLOCKED, sbx.position, sbx.id, 0, 0.0, false)
			_ensure_sandbox_links()
			_ensure_cooler_links()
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
		if item.kind != GraphState.NodeKind.ROUTER and item.kind != GraphState.NodeKind.FIREWALL and item.kind != GraphState.NodeKind.SANDBOX:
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
			if target != null and (target.kind == GraphState.NodeKind.ROUTER or target.kind == GraphState.NodeKind.FIREWALL or target.kind == GraphState.NodeKind.SANDBOX) and target.heat > 0.0:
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
		var swarm_mult: float = SWARM_SPAWN_BOOST if state.swarm_active_timer > 0.0 else 1.0
		item.effective_spawn_rate = item.spawn_rate * spawn_mult * backpressure * swarm_mult
		item.spawn_accumulator += item.effective_spawn_rate * dt

		while item.spawn_accumulator >= 1.0:
			item.spawn_accumulator -= 1.0
			var out_edge: GraphState.GraphEdgeData = _choose_generator_edge(item, outgoing)
			if out_edge == null:
				continue

			var pkt_kind: GraphState.PacketKind = GraphState.PacketKind.NORMAL
			var virus_chance: float = SWARM_VIRUS_CHANCE if state.swarm_active_timer > 0.0 else CORRUPTED_PACKET_CHANCE
			if state.act2_unlocked and _rng.randf() < virus_chance:
				pkt_kind = GraphState.PacketKind.CORRUPTED
				state.total_viruses_spawned += 1
				item.packets_since_anomaly += 1
			else:
				var effective_pity: int = maxi(2, item.anomaly_pity_limit - pity_reduction)
				var effective_chance: float = minf(0.65, item.anomaly_chance + anomaly_bonus)
				if item.packets_since_anomaly >= effective_pity or _rng.randf() < effective_chance:
					pkt_kind = GraphState.PacketKind.ANOMALY
					item.packets_since_anomaly = 0
					state.total_anomalies_spawned += 1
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

		var speed_scale: float = 1.0 if pkt.kind == GraphState.PacketKind.CORRUPTED else global_speed_mult
		pkt.progress += edge.base_speed * pkt.speed_multiplier * thermal_speed_mult * speed_scale * dt
		edge.activity = minf(1.0, edge.activity + dt * 1.8)

		if pkt.progress >= 1.0 and to_node != null:
			if to_node.kind == GraphState.NodeKind.ROUTER:
				_handle_router_arrival(pkt, to_node)
			elif to_node.kind == GraphState.NodeKind.FIREWALL:
				if _handle_firewall_arrival(pkt, to_node, i):
					i -= 1
					continue
			elif to_node.kind == GraphState.NodeKind.SINK:
				_handle_sink_arrival(pkt, to_node)
				state.packets.remove_at(i)
		i -= 1


func _handle_firewall_arrival(pkt: GraphState.PacketData, fw: GraphState.GraphNodeData, index: int) -> bool:
	if pkt.kind == GraphState.PacketKind.CORRUPTED and not fw.is_overheated:
		var fw_heat_gain: float = (
			fw.firewall_heat_per_block
			* upgrades.get_heat_per_packet_multiplier()
			* (1.0 + 0.08 * float(upgrades.get_level("payload_compression")))
		)
		fw.heat = minf(fw.max_heat, fw.heat + fw_heat_gain)
		if fw.heat >= fw.max_heat:
			fw.is_overheated = true
			state.overheat_count += 1
			_emit_event(
				GraphState.EventKind.ROUTER_OVERHEATED,
				fw.position,
				fw.id,
				pkt.id,
				fw.heat,
				false
			)
		state.total_firewall_blocks += 1
		_purge_virus_at_index(index, true)
		return true

	var outgoing: Array[GraphState.GraphEdgeData] = state.get_outgoing_data_edges(fw.id)
	if not outgoing.is_empty():
		pkt.edge_id = outgoing[0].id
		pkt.progress = 0.0
	return false


func _update_auto_sniffer() -> void:
	var chance: float = upgrades.get_auto_sniffer_chance()
	if chance <= 0.0:
		return
	var i: int = state.packets.size() - 1
	while i >= 0:
		var pkt: GraphState.PacketData = state.packets[i]
		if pkt.kind == GraphState.PacketKind.ANOMALY and pkt.progress >= pkt.sniff_trigger_progress and pkt.sniff_roll < chance:
			_harvest_anomaly_at_index(i, 1.0, "sniffer")
			state.total_anomalies_sniffed += 1
		i -= 1


func _hit_hijacked_node(node: GraphState.GraphNodeData) -> void:
	if node.hijack_hp <= 0:
		return
	node.hijack_hp -= 1
	if node.hijack_hp > 0:
		_emit_event(
			GraphState.EventKind.AGENT_HIJACK_HIT,
			node.position,
			node.id,
			0,
			float(node.hijack_hp),
			false
		)
		return
	state.total_agents_evicted += 1
	var triggered_oc: bool = upgrades.has_model_distillation()
	if triggered_oc:
		state.overclock_timer = maxf(state.overclock_timer, OVERCLOCK_DURATION)
	_emit_event(
		GraphState.EventKind.AGENT_EVICTED,
		node.position,
		node.id,
		0,
		OVERCLOCK_DURATION if triggered_oc else 0.0,
		triggered_oc
	)


func _spawn_rogue_agent() -> void:
	state.total_agents_spawned += 1
	var sbx: GraphState.GraphNodeData = state.get_node("sandbox_1")
	if sbx != null and not sbx.is_overheated:
		var trap_heat: float = (
			sbx.sandbox_heat_per_trap
			* upgrades.get_heat_per_packet_multiplier()
			* (1.0 + 0.06 * float(upgrades.get_level("payload_compression")))
		)
		sbx.heat = minf(sbx.max_heat, sbx.heat + trap_heat)
		if sbx.heat >= sbx.max_heat:
			sbx.is_overheated = true
			state.overheat_count += 1
			_emit_event(GraphState.EventKind.ROUTER_OVERHEATED, sbx.position, sbx.id, 0, sbx.heat, false)
		var sbx_edge: GraphState.GraphEdgeData = state.get_edge("edge_sandbox_fw")
		if sbx_edge != null:
			sbx_edge.activity = 1.0
		state.total_agents_trapped += 1
		var triggered_oc: bool = upgrades.has_model_distillation()
		if triggered_oc:
			state.overclock_timer = maxf(state.overclock_timer, OVERCLOCK_DURATION)
		_emit_event(
			GraphState.EventKind.AGENT_EVICTED,
			sbx.position,
			sbx.id,
			0,
			OVERCLOCK_DURATION if triggered_oc else 0.0,
			triggered_oc
		)
		return

	var target: GraphState.GraphNodeData = null
	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind == GraphState.NodeKind.ROUTER and item.hijack_hp <= 0:
			target = item
			break
	if target == null:
		var fw: GraphState.GraphNodeData = state.get_node("firewall_1")
		if fw != null and fw.hijack_hp <= 0:
			target = fw
	if target == null:
		return
	target.hijack_hp = target.hijack_max_hp
	_emit_event(
		GraphState.EventKind.AGENT_HIJACK_STARTED,
		target.position,
		target.id,
		0,
		float(target.hijack_hp),
		true
	)


func _update_act3_threats(dt: float) -> void:
	if not state.act3_unlocked:
		return

	for item: GraphState.GraphNodeData in state.nodes:
		if item.hijack_hp > 0:
			item.heat = minf(item.max_heat, item.heat + HIJACK_HEAT_PER_SEC * dt)
			if not item.is_overheated and item.heat >= item.max_heat:
				item.is_overheated = true
				state.overheat_count += 1
				_emit_event(GraphState.EventKind.ROUTER_OVERHEATED, item.position, item.id, 0, item.heat, false)

	state.hijack_spawn_timer -= dt
	if state.hijack_spawn_timer <= 0.0:
		state.hijack_spawn_timer = HIJACK_INTERVAL
		_spawn_rogue_agent()

	if state.swarm_active_timer > 0.0:
		state.swarm_active_timer = maxf(0.0, state.swarm_active_timer - dt)
		if state.swarm_active_timer <= 0.0:
			state.swarm_cooldown_timer = SWARM_COOLDOWN
			if not state.swarm_breached_this_wave:
				state.total_swarms_survived += 1
				var bounty: float = 0.0
				if upgrades.has_adversarial_bounty():
					var ref_bps: float = maxf(state.current_bytes_per_sec, state.peak_bytes_per_sec * 0.25)
					bounty = ref_bps * SWARM_BOUNTY_SECONDS
					state.total_bytes += bounty
					state.total_bounties_earned += bounty
				_emit_event(
					GraphState.EventKind.SWARM_SURVIVED,
					Vector2(450.0, 385.0),
					"",
					0,
					bounty,
					bounty > 0.0
				)
	elif state.swarm_warning_timer > 0.0:
		state.swarm_warning_timer = maxf(0.0, state.swarm_warning_timer - dt)
		if state.swarm_warning_timer <= 0.0:
			state.swarm_active_timer = SWARM_ACTIVE_DURATION
			state.swarm_breached_this_wave = false
			state.total_swarms_started += 1
			_emit_event(
				GraphState.EventKind.SWARM_STARTED,
				Vector2(450.0, 385.0),
				"",
				0,
				SWARM_ACTIVE_DURATION,
				true
			)
	else:
		state.swarm_cooldown_timer -= dt
		if state.swarm_cooldown_timer <= 0.0:
			state.swarm_warning_timer = SWARM_WARNING_DURATION
			_emit_event(
				GraphState.EventKind.SWARM_WARNING,
				Vector2(450.0, 385.0),
				"",
				0,
				SWARM_WARNING_DURATION,
				true
			)


func _update_thermal_capacitor(dt: float) -> void:
	var has_cap: bool = upgrades.has_thermal_capacitor()
	for item: GraphState.GraphNodeData in state.nodes:
		if item.kind != GraphState.NodeKind.ROUTER and item.kind != GraphState.NodeKind.FIREWALL and item.kind != GraphState.NodeKind.SANDBOX:
			continue
		if item.capacitor_cooldown > 0.0:
			item.capacitor_cooldown = maxf(0.0, item.capacitor_cooldown - dt)
		if has_cap and item.capacitor_cooldown <= 0.0 and item.get_heat_ratio() >= CAPACITOR_HEAT_THRESHOLD:
			var dump_amount: float = item.heat * CAPACITOR_DUMP_FRACTION
			_apply_heat_drain(item, dump_amount)
			item.capacitor_cooldown = CAPACITOR_COOLDOWN
			state.total_capacitor_dumps += 1
			_emit_event(
				GraphState.EventKind.THERMAL_CAPACITOR_FIRED,
				item.position,
				item.id,
				0,
				dump_amount,
				false
			)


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
	var heat_gain: float = (
		router.heat_per_packet
		* upgrades.get_heat_per_packet_multiplier()
		* upgrades.get_thermal_load_multiplier()
	)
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
	if pkt.kind == GraphState.PacketKind.CORRUPTED:
		state.virus_throttle_timer = VIRUS_THROTTLE_DURATION
		state.total_viruses_leaked += 1
		if state.swarm_active_timer > 0.0:
			state.swarm_breached_this_wave = true
		_emit_event(
			GraphState.EventKind.VIRUS_BREACHED,
			sink.position,
			sink.id,
			pkt.id,
			VIRUS_THROTTLE_DURATION,
			true
		)
		return

	var delivered_bytes: float = (
		pkt.base_bytes
		* pkt.value_multiplier
		* upgrades.get_packet_value_multiplier()
		* get_active_throughput_multiplier()
	)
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
	pkt.sniff_roll = _rng.randf()
	pkt.sniff_trigger_progress = 0.45

	var double_chance: float = upgrades.get_double_payload_chance()
	if double_chance > 0.0 and _rng.randf() < double_chance:
		pkt.value_multiplier = upgrades.get_burst_payload_multiplier()
	else:
		pkt.value_multiplier = 1.0

	if pkt_kind == GraphState.PacketKind.ANOMALY:
		pkt.speed_multiplier = upgrades.get_anomaly_speed_multiplier()
		pkt.hit_radius = 28.0 + upgrades.get_anomaly_hit_radius_bonus()
	elif pkt_kind == GraphState.PacketKind.CORRUPTED:
		pkt.speed_multiplier = 0.78 if state.swarm_active_timer > 0.0 else 0.62
		pkt.hit_radius = 34.0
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
	if not state.act2_unlocked and state.current_bytes_per_sec >= ACT2_UNLOCK_BPS:
		state.act2_unlocked = true
		state.act2_unlock_time = state.elapsed_time
		upgrades.set_act2_unlocked(true)
		_emit_event(
			GraphState.EventKind.ACT2_UNLOCKED,
			Vector2(450.0, 385.0),
			"",
			0,
			state.current_bytes_per_sec,
			true
		)
	if not state.act3_unlocked and state.current_bytes_per_sec >= ACT3_UNLOCK_BPS:
		state.act3_unlocked = true
		state.act3_unlock_time = state.elapsed_time
		upgrades.set_act3_unlocked(true)
		state.hijack_spawn_timer = 8.0
		state.swarm_cooldown_timer = 16.0
		_emit_event(
			GraphState.EventKind.ACT3_UNLOCKED,
			Vector2(450.0, 385.0),
			"",
			0,
			state.current_bytes_per_sec,
			true
		)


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
