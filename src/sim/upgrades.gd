class_name Upgrades
extends RefCounted

enum UpgradeTrack {
	THROUGHPUT,
	COOLING,
	ANOMALIES,
	TOPOLOGY,
}


class UpgradeDef extends RefCounted:
	var id: String = ""
	var name: String = ""
	var description: String = ""
	var track: UpgradeTrack = UpgradeTrack.THROUGHPUT
	var base_cost: float = 0.0
	var cost_growth: float = 1.0
	var max_level: int = 1
	var requires_id: String = ""
	var is_win_condition: bool = false
	var requires_act2: bool = false
	var requires_act3: bool = false


var _defs: Array[UpgradeDef] = []
var _levels: Dictionary = {}
var _act2_unlocked: bool = false
var _act3_unlocked: bool = false


func _init() -> void:
	_register_all_definitions()
	reset()


func reset() -> void:
	_levels.clear()
	_act2_unlocked = false
	_act3_unlocked = false
	for def: UpgradeDef in _defs:
		_levels[def.id] = 0


func to_dict() -> Dictionary:
	return {
		"levels": _levels.duplicate(),
		"act2_unlocked": _act2_unlocked,
		"act3_unlocked": _act3_unlocked,
	}


func from_dict(data: Dictionary) -> void:
	reset()
	_act2_unlocked = bool(data.get("act2_unlocked", false))
	_act3_unlocked = bool(data.get("act3_unlocked", false))
	var saved_levels: Variant = data.get("levels", {})
	if saved_levels is Dictionary:
		var levels_dict: Dictionary = saved_levels as Dictionary
		for def: UpgradeDef in _defs:
			if levels_dict.has(def.id):
				var lv: int = int(levels_dict[def.id])
				_levels[def.id] = clampi(lv, 0, def.max_level)


func set_act2_unlocked(unlocked: bool) -> void:
	_act2_unlocked = unlocked


func is_act2_unlocked() -> bool:
	return _act2_unlocked


func set_act3_unlocked(unlocked: bool) -> void:
	_act3_unlocked = unlocked


func is_act3_unlocked() -> bool:
	return _act3_unlocked


func get_all_definitions() -> Array[UpgradeDef]:
	return _defs.duplicate()


func get_definitions_for_track(track: UpgradeTrack, include_win_condition: bool = true) -> Array[UpgradeDef]:
	var result: Array[UpgradeDef] = []
	for def: UpgradeDef in _defs:
		if def.track != track:
			continue
		if not include_win_condition and def.is_win_condition:
			continue
		result.append(def)
	return result


func get_definition(upgrade_id: String) -> UpgradeDef:
	for def: UpgradeDef in _defs:
		if def.id == upgrade_id:
			return def
	return null


func get_win_condition_definition() -> UpgradeDef:
	for def: UpgradeDef in _defs:
		if def.is_win_condition:
			return def
	return null


func get_level(upgrade_id: String) -> int:
	if not _levels.has(upgrade_id):
		return 0
	return int(_levels[upgrade_id])


func is_maxed(upgrade_id: String) -> bool:
	var def: UpgradeDef = get_definition(upgrade_id)
	if def == null:
		return true
	return get_level(upgrade_id) >= def.max_level


func is_prerequisite_met(upgrade_id: String) -> bool:
	var def: UpgradeDef = get_definition(upgrade_id)
	if def == null:
		return false
	if def.requires_act2 and not _act2_unlocked:
		return false
	if def.requires_act3 and not _act3_unlocked:
		return false
	if def.requires_id.is_empty():
		return true
	return get_level(def.requires_id) > 0


func get_next_cost(upgrade_id: String) -> float:
	var def: UpgradeDef = get_definition(upgrade_id)
	if def == null:
		return INF
	var level: int = get_level(upgrade_id)
	if level >= def.max_level:
		return INF
	return floor(def.base_cost * pow(def.cost_growth, float(level)))


func can_purchase(upgrade_id: String, available_bytes: float) -> bool:
	var def: UpgradeDef = get_definition(upgrade_id)
	if def == null:
		return false
	if is_maxed(upgrade_id):
		return false
	if not is_prerequisite_met(upgrade_id):
		return false
	return available_bytes + 0.0001 >= get_next_cost(upgrade_id)


func has_affordable_in_track(
	track: UpgradeTrack,
	available_bytes: float,
	include_win_condition: bool = false
) -> bool:
	var defs: Array[UpgradeDef] = get_definitions_for_track(track, include_win_condition)
	for def: UpgradeDef in defs:
		if can_purchase(def.id, available_bytes):
			return true
	return false


func apply_purchase(upgrade_id: String) -> int:
	var def: UpgradeDef = get_definition(upgrade_id)
	if def == null:
		return 0
	var next_level: int = mini(def.max_level, get_level(upgrade_id) + 1)
	_levels[upgrade_id] = next_level
	return next_level


func get_spawn_rate_multiplier() -> float:
	return 1.0 + 0.25 * float(get_level("packet_clock"))


func get_packet_value_multiplier() -> float:
	return pow(1.50, float(get_level("payload_compression")))


func get_edge_speed_multiplier() -> float:
	return 1.0 + 0.25 * float(get_level("fiber_lines"))


func get_double_payload_chance() -> float:
	return minf(0.85, 0.15 * float(get_level("burst_mux")))


func get_burst_payload_multiplier() -> float:
	var lv: int = get_level("burst_mux")
	if lv <= 1:
		return 2.0
	return 2.0 * pow(1.28, float(lv - 1))


func get_thermal_load_multiplier() -> float:
	return 1.0 + 0.08 * float(get_level("payload_compression")) + 0.06 * float(get_level("burst_mux"))


func get_passive_cool_multiplier() -> float:
	return 1.0 + 0.22 * float(get_level("heatsink_fins"))


func get_hover_cool_multiplier() -> float:
	return 1.0 + 0.28 * float(get_level("active_vents"))


func get_cool_rate_multiplier() -> float:
	return get_passive_cool_multiplier()


func get_router_max_heat_bonus() -> float:
	return 25.0 * float(get_level("thermal_buffer"))


func get_cooler_power_multiplier() -> float:
	return 1.0 + 0.25 * float(get_level("cryo_coolant"))


func get_heat_per_packet_multiplier() -> float:
	return maxf(0.65, 1.0 - 0.04 * float(get_level("cryo_coolant")))


func get_anomaly_chance_bonus() -> float:
	return 0.05 * float(get_level("anomaly_scanner"))


func get_anomaly_pity_reduction() -> int:
	return mini(6, get_level("anomaly_scanner"))


func get_anomaly_burst_multiplier() -> float:
	return 5.0 * pow(1.23, float(get_level("harmonic_burst")))


func get_anomaly_hit_radius_bonus() -> float:
	return 6.0 * float(get_level("stasis_field"))


func get_anomaly_speed_multiplier() -> float:
	return maxf(0.55, 0.85 - 0.06 * float(get_level("stasis_field")))


func has_cursor_magnet() -> bool:
	return get_level("cursor_magnet") > 0


func get_auto_sniffer_chance() -> float:
	return clampf(0.25 * float(get_level("auto_sniffer")), 0.0, 1.0)


func has_firewall() -> bool:
	return get_level("deploy_firewall") > 0


func has_packet_reclamation() -> bool:
	return get_level("packet_reclamation") > 0


func has_thermal_capacitor() -> bool:
	return get_level("thermal_capacitor") > 0


func has_sandbox() -> bool:
	return get_level("deploy_sandbox") > 0


func has_model_distillation() -> bool:
	return get_level("model_distillation") > 0


func has_adversarial_bounty() -> bool:
	return get_level("adversarial_bounty") > 0


func get_auto_harvest_interval() -> float:
	return 0.0


func _register_all_definitions() -> void:
	_defs.clear()

	# THROUGHPUT (4)
	_add_def(
		"packet_clock", "Clock Overdrive", "+25% generator spawn rate",
		UpgradeTrack.THROUGHPUT, 40.0, 3.6, 14
	)
	_add_def(
		"payload_compression", "Payload Compression", "1.5x bytes per packet",
		UpgradeTrack.THROUGHPUT, 65.0, 2.70, 30
	)
	_add_def(
		"fiber_lines", "Fiber Links", "+25% packet edge travel speed",
		UpgradeTrack.THROUGHPUT, 140.0, 4.5, 11
	)
	_add_def(
		"burst_mux", "Burst Multiplexer", "Higher burst chance & 1.28x mult",
		UpgradeTrack.THROUGHPUT, 300.0, 3.50, 22
	)

	# COOLING (5)
	_add_def(
		"heatsink_fins", "Heatsink Fins", "+22% router/firewall passive cooling",
		UpgradeTrack.COOLING, 55.0, 4.0, 12
	)
	_add_def(
		"active_vents", "Hover Turbo Vents", "+28% hover cooling bonus",
		UpgradeTrack.COOLING, 90.0, 4.5, 9
	)
	_add_def(
		"thermal_buffer", "Thermal Buffer", "+25 router/firewall max heat",
		UpgradeTrack.COOLING, 180.0, 5.0, 9
	)
	_add_def(
		"cryo_coolant", "Cryo Coolant", "+25% Cooler power, -4% heat/pkt",
		UpgradeTrack.COOLING, 400.0, 5.0, 10
	)
	_add_def(
		"thermal_capacitor", "Thermal Capacitor", "Auto-dumps 50% heat at 90% (10s CD)",
		UpgradeTrack.COOLING, 1100000000000.0, 1.0, 1, "", false, false, true
	)

	# ANOMALIES (5)
	_add_def(
		"anomaly_scanner", "Anomaly Scanner", "+5% anomaly spawn chance",
		UpgradeTrack.ANOMALIES, 110.0, 5.5, 9
	)
	_add_def(
		"harmonic_burst", "Harmonic Burst", "1.23x anomaly burst multiplier",
		UpgradeTrack.ANOMALIES, 180.0, 3.20, 23
	)
	_add_def(
		"stasis_field", "Stasis Field", "+6px click/magnet radius, -6% speed",
		UpgradeTrack.ANOMALIES, 160.0, 5.5, 7
	)
	_add_def(
		"cursor_magnet", "Cursor Magnet", "Hover collects anomalies automatically",
		UpgradeTrack.ANOMALIES, 3500.0, 1.0, 1
	)
	_add_def(
		"auto_sniffer", "Auto-Sniffer", "+25% auto-capture anomalies on wire",
		UpgradeTrack.ANOMALIES, 15000.0, 18.0, 4
	)

	# TOPOLOGY (10, including final win condition)
	_add_def(
		"deploy_cooler_1", "Deploy Cryo-Cooler", "Add CLR-01 cooling RTR-01 & FW-01",
		UpgradeTrack.TOPOLOGY, 150.0, 1.0, 1
	)
	_add_def(
		"deploy_gen_2", "Deploy GEN-02", "Add GEN-02 feeding all routers",
		UpgradeTrack.TOPOLOGY, 1500.0, 1.0, 1
	)
	_add_def(
		"deploy_router_2", "Deploy RTR-02", "Add RTR-02 splitting load from all gens",
		UpgradeTrack.TOPOLOGY, 25000.0, 1.0, 1
	)
	_add_def(
		"deploy_cooler_2", "Deploy CLR-02", "Add CLR-02 cooling RTR-02 & FW-01",
		UpgradeTrack.TOPOLOGY, 250000.0, 1.0, 1, "deploy_router_2"
	)
	_add_def(
		"deploy_firewall", "Deploy Firewall", "Inline FW-01 auto-purging viruses",
		UpgradeTrack.TOPOLOGY, 18000000000.0, 1.0, 1, "", false, true
	)
	_add_def(
		"packet_reclamation", "Packet Reclamation", "Purged viruses grant 10x payload",
		UpgradeTrack.TOPOLOGY, 800000000000.0, 1.0, 1, "deploy_firewall", false, true
	)
	_add_def(
		"deploy_sandbox", "Deploy Sandbox", "Add SBX-01 trapping Rogue Agents",
		UpgradeTrack.TOPOLOGY, 1500000000000.0, 1.0, 1, "", false, false, true
	)
	_add_def(
		"model_distillation", "Model Distillation", "Evicted/trapped Agents grant 6s 2.5x surge",
		UpgradeTrack.TOPOLOGY, 8000000000000.0, 1.0, 1, "deploy_sandbox", false, false, true
	)
	_add_def(
		"adversarial_bounty", "Adversarial Bounty", "Zero-breach Swarm pays 15s of B/s",
		UpgradeTrack.TOPOLOGY, 20000000000000.0, 1.0, 1, "", false, false, true
	)
	_add_def(
		"system_singularity", "System Singularity", "Transcend network to win run",
		UpgradeTrack.TOPOLOGY, 300000000000000.0, 1.0, 1, "", true
	)


func _add_def(
	id: String,
	display_name: String,
	desc: String,
	track: UpgradeTrack,
	base_cost: float,
	cost_growth: float,
	max_level: int,
	requires_id: String = "",
	is_win_condition: bool = false,
	requires_act2: bool = false,
	requires_act3: bool = false
) -> void:
	var def: UpgradeDef = UpgradeDef.new()
	def.id = id
	def.name = display_name
	def.description = desc
	def.track = track
	def.base_cost = base_cost
	def.cost_growth = cost_growth
	def.max_level = max_level
	def.requires_id = requires_id
	def.is_win_condition = is_win_condition
	def.requires_act2 = requires_act2
	def.requires_act3 = requires_act3
	_defs.append(def)
