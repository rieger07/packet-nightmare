class_name GraphState
extends RefCounted

enum NodeKind {
	GENERATOR,
	ROUTER,
	SINK,
	COOLER,
	FIREWALL,
	SANDBOX,
}

enum EdgeKind {
	DATA,
	COOLING,
	DEFENSE,
}

enum PacketKind {
	NORMAL,
	ANOMALY,
	CORRUPTED,
}

enum EventKind {
	PACKET_SPAWNED,
	PACKET_ROUTED,
	PACKET_DELIVERED,
	ANOMALY_CLICKED,
	ROUTER_OVERHEATED,
	ROUTER_COOLED,
	UPGRADE_PURCHASED,
	NODE_UNLOCKED,
	SINGULARITY_REACHED,
	ACT2_UNLOCKED,
	VIRUS_PURGED,
	VIRUS_BREACHED,
	ACT3_UNLOCKED,
	AGENT_HIJACK_STARTED,
	AGENT_HIJACK_HIT,
	AGENT_EVICTED,
	SWARM_WARNING,
	SWARM_STARTED,
	SWARM_SURVIVED,
	THERMAL_CAPACITOR_FIRED,
}


class GraphNodeData extends RefCounted:
	var id: String = ""
	var kind: NodeKind = NodeKind.GENERATOR
	var label: String = ""
	var position: Vector2 = Vector2.ZERO
	var radius: float = 48.0

	# Generator state
	var spawn_rate: float = 1.5
	var effective_spawn_rate: float = 1.5
	var spawn_accumulator: float = 0.0
	var anomaly_chance: float = 0.12
	var packets_since_anomaly: int = 0
	var anomaly_pity_limit: int = 9
	var next_edge_index: int = 0

	# Router state
	var heat: float = 0.0
	var max_heat: float = 100.0
	var heat_per_packet: float = 12.0
	var passive_cool_rate: float = 10.0
	var hover_cool_bonus: float = 38.0
	var is_hovered: bool = false
	var is_overheated: bool = false
	var overheat_recover_threshold: float = 55.0
	var packets_routed: int = 0

	# Cooler state
	var cooler_power: float = 16.0
	var cooler_hover_bonus: float = 22.0
	var cooler_active_output: float = 0.0

	# Firewall state
	var firewall_heat_per_block: float = 34.0

	# Act 3 Rogue Agent / Sandbox / Thermal Capacitor state
	var hijack_hp: int = 0
	var hijack_max_hp: int = 3
	var sandbox_heat_per_trap: float = 36.0
	var capacitor_cooldown: float = 0.0

	# Sink state
	var packets_received: int = 0
	var total_bytes_delivered: float = 0.0

	func get_heat_ratio() -> float:
		if max_heat <= 0.0:
			return 0.0
		return clampf(heat / max_heat, 0.0, 1.0)


class GraphEdgeData extends RefCounted:
	var id: String = ""
	var kind: EdgeKind = EdgeKind.DATA
	var from_node_id: String = ""
	var to_node_id: String = ""
	var base_speed: float = 0.45
	var max_packets: int = 12
	var activity: float = 0.0


class PacketData extends RefCounted:
	var id: int = 0
	var edge_id: String = ""
	var progress: float = 0.0
	var kind: PacketKind = PacketKind.NORMAL
	var base_bytes: float = 10.0
	var value_multiplier: float = 1.0
	var speed_multiplier: float = 1.0
	var hit_radius: float = 28.0
	var sniff_roll: float = 1.0
	var sniff_trigger_progress: float = 0.45


class SimEvent extends RefCounted:
	var kind: EventKind = EventKind.PACKET_SPAWNED
	var position: Vector2 = Vector2.ZERO
	var node_id: String = ""
	var packet_id: int = 0
	var amount: float = 0.0
	var is_burst: bool = false


var nodes: Array[GraphNodeData] = []
var edges: Array[GraphEdgeData] = []
var packets: Array[PacketData] = []

var total_bytes: float = 0.0
var current_bytes_per_sec: float = 0.0
var peak_bytes_per_sec: float = 0.0
var elapsed_time: float = 0.0
var next_packet_id: int = 1
var total_packets_delivered: int = 0
var total_anomalies_clicked: int = 0
var total_anomalies_spawned: int = 0
var total_anomalies_magnetized: int = 0
var total_anomalies_sniffed: int = 0
var total_viruses_spawned: int = 0
var total_viruses_purged: int = 0
var total_viruses_leaked: int = 0
var total_firewall_blocks: int = 0
var total_heat_vented: float = 0.0
var total_upgrades_purchased: int = 0
var overheat_count: int = 0
var act2_unlocked: bool = false
var act2_unlock_time: float = -1.0
var virus_throttle_timer: float = 0.0
var act3_unlocked: bool = false
var act3_unlock_time: float = -1.0
var overclock_timer: float = 0.0
var hijack_spawn_timer: float = 8.0
var swarm_cooldown_timer: float = 18.0
var swarm_warning_timer: float = 0.0
var swarm_active_timer: float = 0.0
var swarm_breached_this_wave: bool = false
var total_agents_spawned: int = 0
var total_agents_evicted: int = 0
var total_agents_trapped: int = 0
var total_swarms_started: int = 0
var total_swarms_survived: int = 0
var total_capacitor_dumps: int = 0
var total_bounties_earned: float = 0.0
var is_victory: bool = false
var victory_time: float = 0.0


func get_node(node_id: String) -> GraphNodeData:
	for item: GraphNodeData in nodes:
		if item.id == node_id:
			return item
	return null


func get_edge(edge_id: String) -> GraphEdgeData:
	for edge: GraphEdgeData in edges:
		if edge.id == edge_id:
			return edge
	return null


func get_outgoing_edges(node_id: String) -> Array[GraphEdgeData]:
	var result: Array[GraphEdgeData] = []
	for edge: GraphEdgeData in edges:
		if edge.from_node_id == node_id:
			result.append(edge)
	return result


func get_outgoing_data_edges(node_id: String) -> Array[GraphEdgeData]:
	var result: Array[GraphEdgeData] = []
	for edge: GraphEdgeData in edges:
		if edge.from_node_id == node_id and edge.kind == EdgeKind.DATA:
			result.append(edge)
	return result


func get_outgoing_cooling_edges(node_id: String) -> Array[GraphEdgeData]:
	var result: Array[GraphEdgeData] = []
	for edge: GraphEdgeData in edges:
		if edge.from_node_id == node_id and edge.kind == EdgeKind.COOLING:
			result.append(edge)
	return result


func count_packets_on_edge(edge_id: String) -> int:
	var count: int = 0
	for pkt: PacketData in packets:
		if pkt.edge_id == edge_id:
			count += 1
	return count


func get_packet_world_position(packet: PacketData) -> Vector2:
	var edge: GraphEdgeData = get_edge(packet.edge_id)
	if edge == null:
		return Vector2.ZERO
	var from_node: GraphNodeData = get_node(edge.from_node_id)
	var to_node: GraphNodeData = get_node(edge.to_node_id)
	if from_node == null or to_node == null:
		return Vector2.ZERO
	return from_node.position.lerp(to_node.position, clampf(packet.progress, 0.0, 1.0))
