extends SceneTree

const DT: float = 1.0 / 60.0
const STEPS_30S: int = 1800
const STEPS_600S: int = 36000

var _failures: int = 0


func _init() -> void:
	print("=== Packet Nightmare Milestone 2 Sim Balance ===")
	var unattended_bytes: float = _run_unattended_scenario()
	_run_hover_vented_scenario(unattended_bytes)
	_run_anomaly_click_scenario()
	_run_upgrade_catalog_checks()
	_run_cooler_scenario(unattended_bytes)
	_run_singularity_playthrough()

	if _failures > 0:
		printerr("ERROR: sim_balance failed with %d error(s)." % _failures)
		quit(1)
		return

	print("ALL SIM CHECKS PASSED")
	quit(0)


func _run_unattended_scenario() -> float:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()
	for i: int in range(STEPS_30S):
		sim.step(DT)
		sim.consume_events()

	var s: GraphState = sim.state
	print(
		"[Unattended 30s] bytes=%.1f bps=%.1f delivered=%d overheats=%d vented=%.1f"
		% [s.total_bytes, s.current_bytes_per_sec, s.total_packets_delivered, s.overheat_count, s.total_heat_vented]
	)
	_expect(s.total_bytes > 0.0, "Unattended total_bytes must be > 0")
	_expect(s.current_bytes_per_sec > 0.0, "Unattended current_bytes_per_sec must be > 0")
	_expect(s.total_packets_delivered > 0, "Unattended total_packets_delivered must be > 0")
	_expect(s.overheat_count >= 1, "Unattended router must overheat at least once")
	return s.total_bytes


func _run_hover_vented_scenario(unattended_bytes: float) -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()
	sim.set_node_hovered("router_1", true)

	var router: GraphState.GraphNodeData = sim.state.get_node("router_1")
	var peak_heat: float = 0.0
	for i: int in range(STEPS_30S):
		sim.step(DT)
		sim.consume_events()
		if router != null and router.heat > peak_heat:
			peak_heat = router.heat

	var s: GraphState = sim.state
	print(
		"[Hover-Vented 30s] bytes=%.1f bps=%.1f delivered=%d overheats=%d peak_heat=%.1f vented=%.1f"
		% [s.total_bytes, s.current_bytes_per_sec, s.total_packets_delivered, s.overheat_count, peak_heat, s.total_heat_vented]
	)
	_expect(s.overheat_count == 0, "Hover-vented router must not overheat")
	_expect(peak_heat < 50.0, "Hover-vented peak_heat must stay below 50.0")
	_expect(s.total_heat_vented > 100.0, "Hover-vented total_heat_vented must be > 100.0")
	_expect(s.total_bytes > unattended_bytes, "Hover-vented total_bytes must exceed unattended total_bytes")


func _run_anomaly_click_scenario() -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()

	var target_pkt: GraphState.PacketData = null
	for i: int in range(STEPS_30S):
		sim.step(DT)
		for pkt: GraphState.PacketData in sim.state.packets:
			if pkt.kind == GraphState.PacketKind.ANOMALY:
				target_pkt = pkt
				break
		if target_pkt != null:
			break

	_expect(target_pkt != null, "Anomaly packet must spawn within 30s")
	if target_pkt == null:
		return

	var target_id: int = target_pkt.id
	var expected_burst: float = target_pkt.base_bytes * 5.0
	var click_pos: Vector2 = sim.state.get_packet_world_position(target_pkt)

	var miss_burst: float = sim.try_click_at(Vector2(-500.0, -500.0))
	_expect(is_zero_approx(miss_burst), "Clicking empty space must return 0.0")

	var awarded: float = sim.try_click_at(click_pos)
	print("[Anomaly Click] id=%d awarded=%.1f expected=%.1f" % [target_id, awarded, expected_burst])
	_expect(is_equal_approx(awarded, expected_burst), "Anomaly burst must equal base_bytes * 5.0")
	_expect(sim.state.total_anomalies_clicked == 1, "total_anomalies_clicked must equal 1")

	var still_present: bool = false
	for pkt: GraphState.PacketData in sim.state.packets:
		if pkt.id == target_id:
			still_present = true
	_expect(not still_present, "Clicked anomaly packet must be removed from state")


func _run_upgrade_catalog_checks() -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()
	var all_defs: Array[Upgrades.UpgradeDef] = sim.upgrades.get_all_definitions()
	print("[Upgrades] total=%d" % all_defs.size())
	_expect(all_defs.size() >= 15 and all_defs.size() <= 18, "Upgrade count must be between 15 and 18")

	var tracks: Array[Upgrades.UpgradeTrack] = [
		Upgrades.UpgradeTrack.THROUGHPUT,
		Upgrades.UpgradeTrack.COOLING,
		Upgrades.UpgradeTrack.ANOMALIES,
		Upgrades.UpgradeTrack.TOPOLOGY,
	]
	for track: Upgrades.UpgradeTrack in tracks:
		var track_defs: Array[Upgrades.UpgradeDef] = sim.upgrades.get_definitions_for_track(track, true)
		_expect(track_defs.size() >= 4, "Each track must contain at least 4 upgrades")

	var initial_cost: float = sim.upgrades.get_next_cost("packet_clock")
	_expect(not sim.try_purchase_upgrade("packet_clock"), "Unaffordable purchase must return false")
	_expect(is_zero_approx(sim.state.total_bytes), "Failed purchase must not mutate total_bytes")
	_expect(sim.upgrades.get_level("packet_clock") == 0, "Failed purchase must not mutate level")

	sim.state.total_bytes = initial_cost
	_expect(sim.try_purchase_upgrade("packet_clock"), "Affordable purchase must succeed")
	_expect(sim.upgrades.get_level("packet_clock") == 1, "Level must increment after purchase")
	var next_cost: float = sim.upgrades.get_next_cost("packet_clock")
	_expect(next_cost > initial_cost, "Multi-level upgrade cost must increase after purchase")
	_expect(sim.upgrades.get_spawn_rate_multiplier() > 1.0, "Spawn rate multiplier must increase")

	# Prerequisite check: deploy_cooler_2 requires deploy_router_2
	sim.state.total_bytes = 5000.0
	_expect(not sim.try_purchase_upgrade("deploy_cooler_2"), "deploy_cooler_2 must require deploy_router_2")


func _run_cooler_scenario(unattended_bytes: float) -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()
	sim.state.total_bytes = 120.0
	_expect(sim.try_purchase_upgrade("deploy_cooler_1"), "deploy_cooler_1 must purchase for 120 B")
	var cooler: GraphState.GraphNodeData = sim.state.get_node("cooler_1")
	var cooling_edge: GraphState.GraphEdgeData = sim.state.get_edge("edge_cooler1_router1")
	_expect(cooler != null and cooler.kind == GraphState.NodeKind.COOLER, "cooler_1 must be COOLER node")
	_expect(cooling_edge != null and cooling_edge.kind == GraphState.EdgeKind.COOLING, "edge_cooler1_router1 must be COOLING edge")

	for i: int in range(STEPS_30S):
		sim.step(DT)
		sim.consume_events()

	var s: GraphState = sim.state
	print(
		"[Cooler 30s] bytes=%.1f overheats=%d vented=%.1f"
		% [s.total_bytes, s.overheat_count, s.total_heat_vented]
	)
	_expect(s.overheat_count == 0, "CLR-01 must prevent overheat on base generator")
	_expect(s.total_bytes > unattended_bytes, "Cooler-assisted bytes must exceed unattended bytes")

	# Verify hover bonus increases cooler output when router has heat
	var router: GraphState.GraphNodeData = sim.state.get_node("router_1")
	if router != null and cooler != null:
		router.heat = 50.0
		sim.set_node_hovered("cooler_1", true)
		sim.step(DT)
		_expect(cooler.cooler_active_output > cooler.cooler_power, "Hovering CLR-01 must boost cooling output")


func _run_singularity_playthrough() -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()

	var buy_priority: Array[String] = [
		"system_singularity",
		"deploy_cooler_1",
		"deploy_gen_2",
		"deploy_router_2",
		"deploy_cooler_2",
		"payload_compression",
		"packet_clock",
		"harmonic_burst",
		"anomaly_scanner",
		"burst_mux",
		"fiber_lines",
		"cryo_coolant",
		"auto_harvester",
		"stasis_field",
		"heatsink_fins",
		"active_vents",
		"thermal_buffer",
	]

	for tick: int in range(STEPS_600S):
		# Active bot hovers hottest router every tick
		var hottest: GraphState.GraphNodeData = null
		var best_heat: float = -1.0
		for n: GraphState.GraphNodeData in sim.state.nodes:
			if n.kind == GraphState.NodeKind.ROUTER and n.get_heat_ratio() > best_heat:
				hottest = n
				best_heat = n.get_heat_ratio()
		sim.clear_hover()
		if hottest != null:
			hottest.is_hovered = true

		# Click any anomaly packet immediately
		for pkt: GraphState.PacketData in sim.state.packets:
			if pkt.kind == GraphState.PacketKind.ANOMALY:
				sim.try_click_at(sim.state.get_packet_world_position(pkt))
				break

		# Buy highest priority affordable upgrade (always grab singularity first)
		if tick % 15 == 0:
			for upg_id: String in buy_priority:
				if sim.upgrades.can_purchase(upg_id, sim.state.total_bytes):
					sim.try_purchase_upgrade(upg_id)
					break

		sim.step(DT)
		sim.consume_events()
		if sim.state.is_victory:
			break

	var s: GraphState = sim.state
	print(
		"[Singularity Bot] victory=%s time=%.1fs upgrades=%d delivered=%d peak_bps=%.1f anomalies=%d"
		% [str(s.is_victory), s.victory_time, s.total_upgrades_purchased, s.total_packets_delivered, s.peak_bytes_per_sec, s.total_anomalies_clicked]
	)
	_expect(s.is_victory, "Active bot must reach System Singularity within 600s")
	_expect(s.victory_time > 0.0, "victory_time must be > 0.0")
	_expect(s.total_upgrades_purchased >= 8, "Bot should purchase at least 8 upgrades")

	# Verify reset restores baseline state cleanly
	sim.reset_run()
	_expect(not sim.state.is_victory, "Reset must clear is_victory")
	_expect(is_zero_approx(sim.state.total_bytes), "Reset must zero total_bytes")
	_expect(sim.state.nodes.size() == 3, "Reset must restore 3 baseline nodes")
	_expect(sim.state.edges.size() == 2, "Reset must restore 2 baseline edges")
	_expect(sim.upgrades.get_level("system_singularity") == 0, "Reset must reset singularity upgrade level")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		printerr("ERROR: Assertion failed: %s" % message)
		_failures += 1
