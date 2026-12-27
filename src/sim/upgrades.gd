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


var _defs: Array[UpgradeDef] = []
var _levels: Dictionary = {}


func _init() -> void:
	_register_all_definitions()
	reset()


func reset() -> void:
	_levels.clear()
	for def: UpgradeDef in _defs:
		_levels[def.id] = 0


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
	return 1.0 + 0.22 * float(get_level("packet_clock"))


func get_packet_value_multiplier() -> float:
	return 1.0 + 0.35 * float(get_level("payload_compression"))


func get_edge_speed_multiplier() -> float:
	return 1.0 + 0.18 * float(get_level("fiber_lines"))


func get_double_payload_chance() -> float:
	return 0.15 * float(get_level("burst_mux"))


func get_passive_cool_multiplier() -> float:
	return 1.0 + 0.30 * float(get_level("heatsink_fins"))


func get_hover_cool_multiplier() -> float:
	return 1.0 + 0.35 * float(get_level("active_vents"))


func get_cool_rate_multiplier() -> float:
	return get_passive_cool_multiplier()


func get_router_max_heat_bonus() -> float:
	return 25.0 * float(get_level("thermal_buffer"))


func get_cooler_power_multiplier() -> float:
	return 1.0 + 0.40 * float(get_level("cryo_coolant"))


func get_heat_per_packet_multiplier() -> float:
	return maxf(0.55, 1.0 - 0.08 * float(get_level("cryo_coolant")))


func get_anomaly_chance_bonus() -> float:
	return 0.05 * float(get_level("anomaly_scanner"))


func get_anomaly_pity_reduction() -> int:
	return mini(3, get_level("anomaly_scanner"))


func get_anomaly_burst_multiplier() -> float:
	return 5.0 + 1.5 * float(get_level("harmonic_burst"))


func get_anomaly_hit_radius_bonus() -> float:
	return 6.0 * float(get_level("stasis_field"))


func get_anomaly_speed_multiplier() -> float:
	return maxf(0.55, 0.85 - 0.06 * float(get_level("stasis_field")))


func get_auto_harvest_interval() -> float:
	var lv: int = get_level("auto_harvester")
	if lv <= 0:
		return 0.0
	return maxf(2.0, 7.0 - float(lv))


func _register_all_definitions() -> void:
	_defs.clear()

	# THROUGHPUT (4)
	_add_def(
		"packet_clock", "Clock Overdrive", "+22% generator spawn rate",
		UpgradeTrack.THROUGHPUT, 40.0, 1.65, 6
	)
	_add_def(
		"payload_compression", "Payload Compression", "+35% base bytes per packet",
		UpgradeTrack.THROUGHPUT, 75.0, 1.75, 6
	)
	_add_def(
		"fiber_lines", "Fiber Links", "+18% packet edge travel speed",
		UpgradeTrack.THROUGHPUT, 110.0, 1.70, 5
	)
	_add_def(
		"burst_mux", "Burst Multiplexer", "+15% chance for 2x payload packet",
		UpgradeTrack.THROUGHPUT, 320.0, 2.00, 4
	)

	# COOLING (4)
	_add_def(
		"heatsink_fins", "Heatsink Fins", "+30% router passive cooling",
		UpgradeTrack.COOLING, 50.0, 1.65, 6
	)
	_add_def(
		"active_vents", "Hover Turbo Vents", "+35% hover cooling bonus",
		UpgradeTrack.COOLING, 65.0, 1.65, 5
	)
	_add_def(
		"thermal_buffer", "Thermal Buffer", "+25 router max heat capacity",
		UpgradeTrack.COOLING, 140.0, 1.80, 5
	)
	_add_def(
		"cryo_coolant", "Cryo Coolant", "+40% Cooler power, -8% heat/pkt",
		UpgradeTrack.COOLING, 240.0, 1.85, 5
	)

	# ANOMALIES (4)
	_add_def(
		"anomaly_scanner", "Anomaly Scanner", "+5% anomaly spawn chance",
		UpgradeTrack.ANOMALIES, 80.0, 1.75, 5
	)
	_add_def(
		"harmonic_burst", "Harmonic Burst", "+1.5x anomaly burst multiplier",
		UpgradeTrack.ANOMALIES, 150.0, 1.90, 5
	)
	_add_def(
		"stasis_field", "Stasis Field", "+6px click radius, -6% anomaly speed",
		UpgradeTrack.ANOMALIES, 100.0, 1.70, 4
	)
	_add_def(
		"auto_harvester", "Auto-Harvester", "Auto-bursts anomalies periodically",
		UpgradeTrack.ANOMALIES, 450.0, 2.10, 5
	)

	# TOPOLOGY (5, including final win condition)
	_add_def(
		"deploy_cooler_1", "Deploy Cryo-Cooler", "Add CLR-01 cooling RTR-01",
		UpgradeTrack.TOPOLOGY, 120.0, 1.0, 1
	)
	_add_def(
		"deploy_gen_2", "Deploy GEN-02", "Add second generator to RTR-01",
		UpgradeTrack.TOPOLOGY, 350.0, 1.0, 1
	)
	_add_def(
		"deploy_router_2", "Deploy RTR-02", "Add parallel router splitting load",
		UpgradeTrack.TOPOLOGY, 900.0, 1.0, 1
	)
	_add_def(
		"deploy_cooler_2", "Deploy CLR-02", "Add CLR-02 cooling RTR-02 & RTR-01",
		UpgradeTrack.TOPOLOGY, 1600.0, 1.0, 1, "deploy_router_2"
	)
	_add_def(
		"system_singularity", "System Singularity", "Transcend network to win run",
		UpgradeTrack.TOPOLOGY, 12000.0, 1.0, 1, "", true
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
	is_win_condition: bool = false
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
	_defs.append(def)
