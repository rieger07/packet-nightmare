extends SceneTree

const DT: float = 1.0 / 60.0
const STEPS_30S: int = 1800
const STEPS_60S: int = 3600
const MAX_SECONDS: float = 45.0 * 60.0
const MAX_STEPS: int = 45 * 60 * 60
const HOVER_HEAT_THRESHOLD: float = 0.70
const HUMAN_CLICK_COOLDOWN: float = 1.5
const MAGNET_SWEEP_COOLDOWN: float = 0.25
const BOT_DECISION_INTERVAL_TICKS: int = 15
const MAX_BUYS_PER_TICK: int = 8
const ROI_EPSILON: float = 1e-12

const TARGET_FIRST_UPGRADE_MAX: float = 20.0
const TARGET_MAX_DEAD_ZONE: float = 120.0
const TARGET_SINGULARITY_MIN: float = 15.0 * 60.0
const TARGET_SINGULARITY_MAX: float = 25.0 * 60.0

const MILESTONE_THRESHOLDS: Array[float] = [1.0e3, 1.0e6, 1.0e9, 1.0e12]
const MILESTONE_LABELS: Array[String] = ["1 KB/s", "1 MB/s", "1 GB/s", "1 TB/s"]

var _failures: int = 0


func _init() -> void:
	print("=== Packet Nightmare Milestone 3 Sim Balance ===")
	var unattended_bytes: float = _run_unattended_scenario()
	_run_hover_vented_scenario(unattended_bytes)
	_run_anomaly_click_scenario()
	_run_upgrade_catalog_checks()
	_run_cooler_scenario(unattended_bytes)
	_run_automation_and_act2_checks()
	_run_act3_checks()
	_run_save_load_roundtrip_check()
	_run_milestone_3_playthrough()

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
	_expect(all_defs.size() >= 15 and all_defs.size() <= 26, "Upgrade count must be between 15 and 26")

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
	sim.state.total_bytes = sim.upgrades.get_next_cost("deploy_cooler_2") * 2.0
	_expect(not sim.try_purchase_upgrade("deploy_cooler_2"), "deploy_cooler_2 must require deploy_router_2")

	# Act 2 gate check: deploy_firewall requires Act 2 unlock
	sim.state.total_bytes = sim.upgrades.get_next_cost("deploy_firewall") * 2.0
	_expect(not sim.try_purchase_upgrade("deploy_firewall"), "deploy_firewall must require Act 2 unlock")

	# Act 3 gate check: deploy_sandbox requires Act 3 unlock
	sim.state.total_bytes = sim.upgrades.get_next_cost("deploy_sandbox") * 2.0
	_expect(not sim.try_purchase_upgrade("deploy_sandbox"), "deploy_sandbox must require Act 3 unlock")


func _run_cooler_scenario(unattended_bytes: float) -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()
	var cooler_cost: float = sim.upgrades.get_next_cost("deploy_cooler_1")
	sim.state.total_bytes = cooler_cost
	_expect(sim.try_purchase_upgrade("deploy_cooler_1"), "deploy_cooler_1 must purchase at its configured cost")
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


func _run_automation_and_act2_checks() -> void:
	# 1. Base anomaly spawn cadence (~4-6s)
	var sim_cadence: PacketSim = PacketSim.new(1337)
	sim_cadence.setup_milestone_1_graph()
	sim_cadence.set_node_hovered("router_1", true)
	for i: int in range(STEPS_60S):
		sim_cadence.step(DT)
		sim_cadence.consume_events()
	var spawned: int = sim_cadence.state.total_anomalies_spawned
	var avg_interval: float = 60.0 / float(maxi(1, spawned))
	print("[Anomaly Cadence 60s] spawned=%d avg_interval=%.2fs" % [spawned, avg_interval])
	_expect(spawned >= 8 and spawned <= 18, "Base anomaly spawns in 60s must be 8-18 (~1 every 4-6s)")

	# 2. Cursor Magnet collects anomalies without clicking
	var sim_mag: PacketSim = PacketSim.new(1337)
	sim_mag.setup_milestone_1_graph()
	sim_mag.state.total_bytes = sim_mag.upgrades.get_next_cost("cursor_magnet")
	_expect(sim_mag.try_purchase_upgrade("cursor_magnet"), "cursor_magnet must purchase")
	var mag_collected: bool = false
	for i: int in range(STEPS_30S):
		sim_mag.step(DT)
		for pkt: GraphState.PacketData in sim_mag.state.packets:
			if pkt.kind == GraphState.PacketKind.ANOMALY:
				sim_mag.set_pointer_position(sim_mag.state.get_packet_world_position(pkt))
				if sim_mag.state.total_anomalies_magnetized >= 1:
					mag_collected = true
				break
		if mag_collected:
			break
	_expect(mag_collected, "Cursor Magnet must collect anomaly on hover without clicking")

	# 3. Auto-Sniffer level 4 captures 100% of anomalies on the wire
	var sim_sniff: PacketSim = PacketSim.new(1337)
	sim_sniff.setup_milestone_1_graph()
	sim_sniff.set_node_hovered("router_1", true)
	for lv_i: int in range(4):
		sim_sniff.state.total_bytes = sim_sniff.upgrades.get_next_cost("auto_sniffer")
		_expect(sim_sniff.try_purchase_upgrade("auto_sniffer"), "auto_sniffer level %d must purchase" % (lv_i + 1))
	_expect(is_equal_approx(sim_sniff.upgrades.get_auto_sniffer_chance(), 1.0), "auto_sniffer lv4 must reach 100%")
	for i: int in range(STEPS_30S):
		sim_sniff.step(DT)
		sim_sniff.consume_events()
	_expect(sim_sniff.state.total_anomalies_sniffed >= 3, "Auto-Sniffer lv4 must capture anomalies on the wire")
	_expect(sim_sniff.state.total_anomalies_sniffed >= sim_sniff.state.total_anomalies_spawned - 2, "Auto-Sniffer lv4 must capture ~100% of anomalies")

	# 4. Act 2 virus breach throttle + manual purge + Firewall auto-purge + Packet Reclamation 10x
	var sim_v: PacketSim = PacketSim.new(1337)
	sim_v.setup_milestone_1_graph()
	sim_v.state.act2_unlocked = true
	sim_v.upgrades.set_act2_unlocked(true)
	sim_v.state.packets.clear()

	# Breach test: corrupted packet hits sink_1
	var breach_pkt: GraphState.PacketData = sim_v._create_packet("edge_router_sink", GraphState.PacketKind.CORRUPTED, 0.99)
	sim_v.state.packets.append(breach_pkt)
	sim_v.step(0.05)
	_expect(sim_v.state.total_viruses_leaked == 1, "Virus reaching sink must increment leaked count")
	_expect(sim_v.state.virus_throttle_timer > 4.5, "Virus breach must apply 5s throttle timer")
	_expect(is_equal_approx(sim_v.get_active_throughput_multiplier(), 0.50), "Virus throttle must cut throughput by 50%")

	# Manual purge test
	sim_v.state.virus_throttle_timer = 0.0
	sim_v.state.packets.clear()
	var manual_pkt: GraphState.PacketData = sim_v._create_packet("edge_gen_router", GraphState.PacketKind.CORRUPTED, 0.50)
	sim_v.state.packets.append(manual_pkt)
	var manual_pos: Vector2 = sim_v.state.get_packet_world_position(manual_pkt)
	sim_v.try_click_at(manual_pos)
	_expect(sim_v.state.total_viruses_purged == 1, "Clicking corrupted packet must purge it")

	# Firewall auto-purge + heat + Reclamation 10x test
	sim_v.state.total_bytes = sim_v.upgrades.get_next_cost("deploy_firewall")
	_expect(sim_v.try_purchase_upgrade("deploy_firewall"), "deploy_firewall must purchase in Act 2")
	sim_v.state.total_bytes = sim_v.upgrades.get_next_cost("packet_reclamation")
	_expect(sim_v.try_purchase_upgrade("packet_reclamation"), "packet_reclamation must purchase after firewall")
	var fw: GraphState.GraphNodeData = sim_v.state.get_node("firewall_1")
	_expect(fw != null and fw.kind == GraphState.NodeKind.FIREWALL, "firewall_1 must be FIREWALL node")
	# Verify symmetric links when all topology nodes are unlocked
	sim_v.state.total_bytes = sim_v.upgrades.get_next_cost("deploy_gen_2")
	_expect(sim_v.try_purchase_upgrade("deploy_gen_2"), "deploy_gen_2 must purchase")
	sim_v.state.total_bytes = sim_v.upgrades.get_next_cost("deploy_router_2")
	_expect(sim_v.try_purchase_upgrade("deploy_router_2"), "deploy_router_2 must purchase")
	sim_v.state.total_bytes = sim_v.upgrades.get_next_cost("deploy_cooler_1")
	_expect(sim_v.try_purchase_upgrade("deploy_cooler_1"), "deploy_cooler_1 must purchase")
	sim_v.state.total_bytes = sim_v.upgrades.get_next_cost("deploy_cooler_2")
	_expect(sim_v.try_purchase_upgrade("deploy_cooler_2"), "deploy_cooler_2 must purchase")
	_expect(sim_v.state.get_edge("edge_gen2_router2") != null, "GEN-02 must connect to RTR-02")
	_expect(sim_v.state.get_edge("edge_gen1_router2") != null, "GEN-01 must connect to RTR-02")
	_expect(sim_v.state.get_edge("edge_cooler1_firewall1") != null, "CLR-01 must cool FW-01")
	_expect(sim_v.state.get_edge("edge_cooler2_firewall1") != null, "CLR-02 must cool FW-01")
	_expect(sim_v.state.get_edge("edge_router1_fw") != null, "RTR-01 must route inline through FW-01")
	_expect(sim_v.state.get_edge("edge_router2_fw") != null, "RTR-02 must route inline through FW-01")
	_expect(sim_v.state.get_edge("edge_fw_sink") != null, "FW-01 must output to SINK-01")

	sim_v.state.total_bytes = 0.0
	sim_v.state.packets.clear()
	var fw_pkt: GraphState.PacketData = sim_v._create_packet("edge_router1_fw", GraphState.PacketKind.CORRUPTED, 0.96)
	fw_pkt.value_multiplier = 1.0
	sim_v.state.packets.append(fw_pkt)
	sim_v.step(0.10)
	sim_v.step(0.10)
	_expect(sim_v.state.total_firewall_blocks == 1, "Firewall must auto-purge incoming virus")
	_expect(fw != null and fw.heat > 0.0, "Firewall blocking virus must generate heat")
	_expect(is_equal_approx(sim_v.state.total_bytes, 100.0), "Packet Reclamation must award 10x payload (10 * 10 = 100 B)")
	print("[Act 2 Checks] leaked=%d manual_purge=1 fw_blocks=%d reclaimed=%.1fB" % [sim_v.state.total_viruses_leaked, sim_v.state.total_firewall_blocks, sim_v.state.total_bytes])


func _run_act3_checks() -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()
	sim.state.act2_unlocked = true
	sim.upgrades.set_act2_unlocked(true)
	sim.state.act3_unlocked = true
	sim.upgrades.set_act3_unlocked(true)
	sim.state.hijack_spawn_timer = 999.0
	sim.state.swarm_cooldown_timer = 999.0

	# 1. Node Hijack siphon (-35%) + 3-click eviction
	sim._spawn_rogue_agent()
	var hijacked: GraphState.GraphNodeData = sim.get_hijacked_node()
	_expect(hijacked != null and hijacked.hijack_hp == 3, "Rogue Agent must hijack a node with 3 HP")
	_expect(is_equal_approx(sim.get_active_throughput_multiplier(), 0.65), "Hijack must siphon -35% throughput")
	if hijacked != null:
		sim.try_click_at(hijacked.position)
		_expect(hijacked.hijack_hp == 2, "First click on hijacked node must reduce HP to 2")
		sim.try_click_at(hijacked.position)
		sim.try_click_at(hijacked.position)
	_expect(sim.get_hijacked_node() == null, "Three clicks must evict Rogue Agent")
	_expect(sim.state.total_agents_evicted == 1, "total_agents_evicted must increment to 1")

	# 2. Sandbox auto-trap + heat + Model Distillation 2.5x Overclock
	sim.state.total_bytes = 1.0e14
	_expect(sim.try_purchase_upgrade("deploy_sandbox"), "deploy_sandbox must purchase in Act 3")
	_expect(sim.try_purchase_upgrade("model_distillation"), "model_distillation must purchase after sandbox")
	var sbx: GraphState.GraphNodeData = sim.state.get_node("sandbox_1")
	_expect(sbx != null and sbx.kind == GraphState.NodeKind.SANDBOX, "sandbox_1 must be SANDBOX node")
	sim._spawn_rogue_agent()
	_expect(sim.state.total_agents_trapped == 1, "Sandbox must trap Rogue Agent")
	_expect(sbx != null and sbx.heat > 0.0, "Trapping Rogue Agent must heat Sandbox")
	_expect(sim.state.overclock_timer > 5.0, "Model Distillation must trigger 6s Overclock")
	_expect(is_equal_approx(sim.get_active_throughput_multiplier(), 2.5), "Overclock must multiply throughput by 2.5x")

	# 3. Swarm wave warning -> active -> survived bounty
	_expect(sim.try_purchase_upgrade("adversarial_bounty"), "adversarial_bounty must purchase in Act 3")
	sim.state.current_bytes_per_sec = 1000.0
	sim.state.peak_bytes_per_sec = 1000.0
	sim.state.swarm_warning_timer = 0.01
	sim.step(0.05)
	_expect(sim.state.total_swarms_started == 1, "Swarm warning expiration must start wave")
	sim.state.swarm_active_timer = 0.01
	sim.state.swarm_breached_this_wave = false
	var bytes_before: float = sim.state.total_bytes
	sim.step(0.05)
	_expect(sim.state.total_swarms_survived == 1, "Zero-breach swarm must count as survived")
	_expect(sim.state.total_bytes > bytes_before, "Adversarial Bounty must award currency on survived swarm")

	# 4. Thermal Capacitor auto-dump at 90% heat
	_expect(sim.try_purchase_upgrade("thermal_capacitor"), "thermal_capacitor must purchase in Act 3")
	var rtr: GraphState.GraphNodeData = sim.state.get_node("router_1")
	if rtr != null:
		rtr.heat = rtr.max_heat * 0.95
		sim.step(DT)
		_expect(sim.state.total_capacitor_dumps == 1, "Thermal Capacitor must fire at >= 90% heat")
		_expect(rtr.heat < rtr.max_heat * 0.60, "Thermal Capacitor must dump 50% heat")
	print("[Act 3 Checks] evicted=1 trapped=1 swarms=1 cap_dumps=%d bounty=%.1fB" % [sim.state.total_capacitor_dumps, sim.state.total_bounties_earned])


func _run_save_load_roundtrip_check() -> void:
	var sim_a: PacketSim = PacketSim.new(1337)
	sim_a.setup_milestone_1_graph()
	sim_a.state.total_bytes = 1.0e14
	_expect(sim_a.try_purchase_upgrade("packet_clock"), "Save check: buy packet_clock")
	_expect(sim_a.try_purchase_upgrade("payload_compression"), "Save check: buy payload_compression")
	_expect(sim_a.try_purchase_upgrade("cursor_magnet"), "Save check: buy cursor_magnet")
	_expect(sim_a.try_purchase_upgrade("auto_sniffer"), "Save check: buy auto_sniffer")
	_expect(sim_a.try_purchase_upgrade("deploy_cooler_1"), "Save check: buy deploy_cooler_1")
	_expect(sim_a.try_purchase_upgrade("deploy_gen_2"), "Save check: buy deploy_gen_2")
	_expect(sim_a.try_purchase_upgrade("deploy_router_2"), "Save check: buy deploy_router_2")
	_expect(sim_a.try_purchase_upgrade("deploy_cooler_2"), "Save check: buy deploy_cooler_2")
	sim_a.state.act2_unlocked = true
	sim_a.state.act2_unlock_time = 123.4
	sim_a.upgrades.set_act2_unlocked(true)
	_expect(sim_a.try_purchase_upgrade("deploy_firewall"), "Save check: buy deploy_firewall")
	_expect(sim_a.try_purchase_upgrade("packet_reclamation"), "Save check: buy packet_reclamation")
	sim_a.state.act3_unlocked = true
	sim_a.state.act3_unlock_time = 456.7
	sim_a.upgrades.set_act3_unlocked(true)
	_expect(sim_a.try_purchase_upgrade("thermal_capacitor"), "Save check: buy thermal_capacitor")
	_expect(sim_a.try_purchase_upgrade("deploy_sandbox"), "Save check: buy deploy_sandbox")
	_expect(sim_a.try_purchase_upgrade("model_distillation"), "Save check: buy model_distillation")
	_expect(sim_a.try_purchase_upgrade("adversarial_bounty"), "Save check: buy adversarial_bounty")
	for i: int in range(120):
		sim_a.step(DT)
		sim_a.consume_events()

	var rtr: GraphState.GraphNodeData = sim_a.state.get_node("router_1")
	if rtr != null:
		rtr.heat = 42.5
	var json_str: String = JSON.stringify(sim_a.to_dict())
	var parsed: Variant = JSON.parse_string(json_str)
	_expect(parsed is Dictionary, "Save JSON must parse back to Dictionary")

	var sim_b: PacketSim = PacketSim.new(999)
	sim_b.setup_milestone_1_graph()
	_expect(not sim_b.from_dict({}), "from_dict({}) must return false without loading")
	_expect(sim_b.from_dict(parsed as Dictionary), "from_dict must load valid serialized data")

	_expect(is_equal_approx(sim_b.state.total_bytes, sim_a.state.total_bytes), "Save round-trip must preserve total_bytes")
	_expect(is_equal_approx(sim_b.state.elapsed_time, sim_a.state.elapsed_time), "Save round-trip must preserve elapsed_time")
	_expect(sim_b.state.act2_unlocked == sim_a.state.act2_unlocked, "Save round-trip must preserve act2_unlocked")
	_expect(sim_b.upgrades.is_act2_unlocked(), "Save round-trip must sync upgrades act2 flag")
	_expect(sim_b.state.act3_unlocked == sim_a.state.act3_unlocked, "Save round-trip must preserve act3_unlocked")
	_expect(sim_b.upgrades.is_act3_unlocked(), "Save round-trip must sync upgrades act3 flag")
	_expect(sim_b.state.nodes.size() == 9, "Save round-trip must rebuild all 9 unlocked nodes")
	_expect(sim_b.state.edges.size() == sim_a.state.edges.size(), "Save round-trip must rebuild matching edges")
	_expect(sim_b.upgrades.get_level("packet_clock") == 1, "Save round-trip must restore packet_clock level")
	_expect(sim_b.upgrades.has_cursor_magnet(), "Save round-trip must restore cursor_magnet")
	_expect(sim_b.upgrades.has_firewall(), "Save round-trip must restore deploy_firewall")
	_expect(sim_b.upgrades.has_packet_reclamation(), "Save round-trip must restore packet_reclamation")
	_expect(sim_b.upgrades.has_sandbox(), "Save round-trip must restore deploy_sandbox")
	_expect(sim_b.upgrades.has_thermal_capacitor(), "Save round-trip must restore thermal_capacitor")
	_expect(sim_b.upgrades.has_model_distillation(), "Save round-trip must restore model_distillation")
	_expect(sim_b.upgrades.has_adversarial_bounty(), "Save round-trip must restore adversarial_bounty")
	_expect(sim_b.state.total_upgrades_purchased == sim_a.state.total_upgrades_purchased, "Save round-trip must restore upgrade count")
	var rtr_b: GraphState.GraphNodeData = sim_b.state.get_node("router_1")
	_expect(rtr_b != null and is_equal_approx(rtr_b.heat, 42.5), "Save round-trip must restore router heat")
	var sink_b: GraphState.GraphNodeData = sim_b.state.get_node("sink_1")
	var sink_a: GraphState.GraphNodeData = sim_a.state.get_node("sink_1")
	_expect(sink_b != null and sink_a != null and is_equal_approx(sink_b.total_bytes_delivered, sink_a.total_bytes_delivered), "Save round-trip must restore sink delivered bytes")

	sim_b.step(DT)
	print("[Save/Load Round-Trip] nodes=%d edges=%d bytes=%.1f OK" % [sim_b.state.nodes.size(), sim_b.state.edges.size(), sim_b.state.total_bytes])


func _run_milestone_3_playthrough() -> void:
	var sim: PacketSim = PacketSim.new(1337)
	sim.setup_milestone_1_graph()

	var click_cooldown: float = 0.0
	var magnet_sweep_cooldown: float = 0.0
	var bot_manual_anomalies: int = 0
	var bot_manual_viruses: int = 0

	var first_upgrade_time: float = -1.0
	var first_upgrade_id: String = ""
	var last_upgrade_time: float = -1.0
	var max_dead_zone: float = 0.0
	var dead_zone_start: float = 0.0
	var dead_zone_end: float = 0.0
	var dead_zone_upgrade_id: String = ""
	var magnet_time: float = -1.0
	var sniffer_max_time: float = -1.0
	var firewall_time: float = -1.0
	var reclamation_time: float = -1.0
	var capacitor_time: float = -1.0
	var sandbox_time: float = -1.0
	var distillation_time: float = -1.0
	var bounty_time: float = -1.0

	var milestone_times: Array[float] = [-1.0, -1.0, -1.0, -1.0]
	var milestone_bps: Array[float] = [0.0, 0.0, 0.0, 0.0]

	var all_defs: Array[Upgrades.UpgradeDef] = sim.upgrades.get_all_definitions()

	for tick: int in range(MAX_STEPS):
		click_cooldown = maxf(0.0, click_cooldown - DT)
		magnet_sweep_cooldown = maxf(0.0, magnet_sweep_cooldown - DT)

		# 1. Hover hottest overheating / >70% heat Router or Firewall; else sweep magnet over anomalies
		_update_bot_pointer(sim, magnet_sweep_cooldown)
		if magnet_sweep_cooldown <= 0.0 and sim.upgrades.has_cursor_magnet():
			magnet_sweep_cooldown = MAGNET_SWEEP_COOLDOWN

		# 2. Human-capped manual clicking (max 1 click every 1.5s)
		#    Priority 1: purge red Corrupted Packets until Firewall is online and not overheated
		#    Priority 2: click hijacked nodes (3x to evict Rogue Agent)
		#    Priority 3: click anomalies (until Cursor Magnet takes over)
		if click_cooldown <= 0.0:
			var fw: GraphState.GraphNodeData = sim.state.get_node("firewall_1")
			var need_manual_purge: bool = (fw == null or fw.is_overheated)
			var did_click: bool = false
			if need_manual_purge:
				var urgent_virus: GraphState.PacketData = _find_urgent_virus(sim)
				if urgent_virus != null:
					sim.try_click_at(sim.state.get_packet_world_position(urgent_virus))
					click_cooldown = HUMAN_CLICK_COOLDOWN
					bot_manual_viruses += 1
					did_click = true
			if not did_click:
				var hijacked_node: GraphState.GraphNodeData = sim.get_hijacked_node()
				if hijacked_node != null:
					sim.try_click_at(hijacked_node.position)
					click_cooldown = HUMAN_CLICK_COOLDOWN
					did_click = true
			if not did_click and not sim.upgrades.has_cursor_magnet():
				var anomaly_pkt: GraphState.PacketData = _find_clickable_anomaly(sim)
				if anomaly_pkt != null:
					var awarded: float = sim.try_click_at(sim.state.get_packet_world_position(anomaly_pkt))
					if awarded > 0.0:
						click_cooldown = HUMAN_CLICK_COOLDOWN
						bot_manual_anomalies += 1

		# 3. Purchase highest-ROI affordable upgrade (cheapest on tie)
		if tick % BOT_DECISION_INTERVAL_TICKS == 0:
			for _buy_idx: int in range(MAX_BUYS_PER_TICK):
				if sim.state.is_victory:
					break
				var picked_id: String = _pick_best_upgrade(sim, all_defs)
				if picked_id.is_empty():
					break
				if not sim.try_purchase_upgrade(picked_id):
					break
				var buy_time: float = sim.state.elapsed_time
				if picked_id == "cursor_magnet" and magnet_time < 0.0:
					magnet_time = buy_time
				elif picked_id == "auto_sniffer" and sim.upgrades.get_level("auto_sniffer") >= 4 and sniffer_max_time < 0.0:
					sniffer_max_time = buy_time
				elif picked_id == "deploy_firewall" and firewall_time < 0.0:
					firewall_time = buy_time
				elif picked_id == "packet_reclamation" and reclamation_time < 0.0:
					reclamation_time = buy_time
				elif picked_id == "thermal_capacitor" and capacitor_time < 0.0:
					capacitor_time = buy_time
				elif picked_id == "deploy_sandbox" and sandbox_time < 0.0:
					sandbox_time = buy_time
				elif picked_id == "model_distillation" and distillation_time < 0.0:
					distillation_time = buy_time
				elif picked_id == "adversarial_bounty" and bounty_time < 0.0:
					bounty_time = buy_time

				if first_upgrade_time < 0.0:
					first_upgrade_time = buy_time
					first_upgrade_id = picked_id
				else:
					var gap: float = buy_time - last_upgrade_time
					if gap > max_dead_zone:
						max_dead_zone = gap
						dead_zone_start = last_upgrade_time
						dead_zone_end = buy_time
						dead_zone_upgrade_id = picked_id
				last_upgrade_time = buy_time

		sim.step(DT)
		sim.consume_events()

		# Track throughput milestones
		var bps: float = sim.state.current_bytes_per_sec
		for m_idx: int in range(MILESTONE_THRESHOLDS.size()):
			if milestone_times[m_idx] < 0.0 and bps >= MILESTONE_THRESHOLDS[m_idx]:
				milestone_times[m_idx] = sim.state.elapsed_time
				milestone_bps[m_idx] = bps

		if sim.state.is_victory:
			break

	var s: GraphState = sim.state
	var first_ok: bool = first_upgrade_time >= 0.0 and first_upgrade_time < TARGET_FIRST_UPGRADE_MAX
	var dz_ok: bool = max_dead_zone < TARGET_MAX_DEAD_ZONE
	var sing_ok: bool = (
		s.is_victory
		and s.victory_time >= TARGET_SINGULARITY_MIN
		and s.victory_time <= TARGET_SINGULARITY_MAX
	)

	print("")
	print("+----------------------------------+-----------------------------+--------+")
	print("| METRIC                           | VALUE                       | TARGET |")
	print("+----------------------------------+-----------------------------+--------+")
	var first_str: String = "NONE" if first_upgrade_time < 0.0 else ("%s (%.1fs)" % [_format_time(first_upgrade_time), first_upgrade_time])
	print("| %-32s | %-27s | %-6s |" % ["First Upgrade (" + first_upgrade_id + ")", first_str, "PASS" if first_ok else "FAIL"])
	var dz_str: String = "%.1fs (%s->%s)" % [max_dead_zone, _format_time_short(dead_zone_start), _format_time_short(dead_zone_end)]
	print("| %-32s | %-27s | %-6s |" % ["Max Dead Zone (< 120s)", dz_str, "PASS" if dz_ok else "FAIL"])
	var sing_str: String = "FAILED TO COMPLETE"
	if s.is_victory:
		sing_str = "%s (%.1f min)" % [_format_time(s.victory_time), s.victory_time / 60.0]
	print("| %-32s | %-27s | %-6s |" % ["System Singularity (15-25m)", sing_str, "PASS" if sing_ok else "FAIL"])
	print("| %-32s | %-27s | %-6s |" % ["Dead Zone Ended By", dead_zone_upgrade_id, "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Upgrades Purchased", str(s.total_upgrades_purchased), "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Peak Throughput", _format_bps(s.peak_bytes_per_sec), "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Cursor Magnet Unlock", _format_time(magnet_time) if magnet_time >= 0.0 else "NOT BOUGHT", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Auto-Sniffer 100% Unlock", _format_time(sniffer_max_time) if sniffer_max_time >= 0.0 else "NOT MAXED", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Firewall Unlock", _format_time(firewall_time) if firewall_time >= 0.0 else "NOT BOUGHT", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Packet Reclamation Unlock", _format_time(reclamation_time) if reclamation_time >= 0.0 else "NOT BOUGHT", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Act 3 (50 GB/s) Unlock", _format_time(s.act3_unlock_time) if s.act3_unlocked else "NOT REACHED", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Thermal Capacitor Unlock", _format_time(capacitor_time) if capacitor_time >= 0.0 else "NOT BOUGHT", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Sandbox Unlock", _format_time(sandbox_time) if sandbox_time >= 0.0 else "NOT BOUGHT", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Model Distillation Unlock", _format_time(distillation_time) if distillation_time >= 0.0 else "NOT BOUGHT", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Adversarial Bounty Unlock", _format_time(bounty_time) if bounty_time >= 0.0 else "NOT BOUGHT", "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Anomalies (Man/Mag/Snf/Spn)", "%d/%d/%d/%d" % [bot_manual_anomalies, s.total_anomalies_magnetized, s.total_anomalies_sniffed, s.total_anomalies_spawned], "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Viruses (Man/FW/Leak/Spn)", "%d/%d/%d/%d" % [bot_manual_viruses, s.total_firewall_blocks, s.total_viruses_leaked, s.total_viruses_spawned], "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Agents (Evict/Trap/Spawn)", "%d/%d/%d" % [s.total_agents_evicted, s.total_agents_trapped, s.total_agents_spawned], "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Swarms (Surv/Start) / CapDumps", "%d/%d / %d" % [s.total_swarms_survived, s.total_swarms_started, s.total_capacitor_dumps], "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Packets Delivered", str(s.total_packets_delivered), "INFO"])
	print("| %-32s | %-27s | %-6s |" % ["Node Overheats", str(s.overheat_count), "INFO"])
	print("+----------------------------------+-----------------------------+--------+")
	print("")
	print("+--------------------+--------------+----------------+")
	print("| MILESTONE          | TIMESTAMP    | RATE AT HIT    |")
	print("+--------------------+--------------+----------------+")
	for m_idx: int in range(MILESTONE_LABELS.size()):
		var t_val: float = milestone_times[m_idx]
		var t_str: String = _format_time(t_val) if t_val >= 0.0 else "NOT REACHED"
		var r_str: String = _format_bps(milestone_bps[m_idx]) if t_val >= 0.0 else "-"
		print("| %-18s | %-12s | %-14s |" % [MILESTONE_LABELS[m_idx], t_str, r_str])
	var fin_t_str: String = _format_time(s.victory_time) if s.is_victory else "FAILED (>45m)"
	var fin_r_str: String = _format_bps(s.current_bytes_per_sec) if s.is_victory else "FAILED"
	print("| %-18s | %-12s | %-14s |" % ["System Singularity", fin_t_str, fin_r_str])
	print("+--------------------+--------------+----------------+")
	print("")

	_expect(first_ok, "First upgrade must be purchased in < 20.0s (got %.2fs)" % first_upgrade_time)
	_expect(dz_ok, "Max dead zone must be < 120.0s (got %.2fs)" % max_dead_zone)
	_expect(s.is_victory, "Bot must reach System Singularity within 45 minutes")
	_expect(sing_ok, "Time to System Singularity must be 15-25 minutes (got %.2f min)" % (s.victory_time / 60.0))
	for m_idx: int in range(MILESTONE_LABELS.size()):
		_expect(milestone_times[m_idx] >= 0.0, "Milestone %s must be reached" % MILESTONE_LABELS[m_idx])

	# Verify reset restores baseline state cleanly
	sim.reset_run()
	_expect(not sim.state.is_victory, "Reset must clear is_victory")
	_expect(not sim.state.act2_unlocked, "Reset must clear act2_unlocked")
	_expect(is_zero_approx(sim.state.total_bytes), "Reset must zero total_bytes")
	_expect(sim.state.nodes.size() == 3, "Reset must restore 3 baseline nodes")
	_expect(sim.state.edges.size() == 2, "Reset must restore 2 baseline edges")
	_expect(sim.upgrades.get_level("system_singularity") == 0, "Reset must reset singularity upgrade level")


func _update_bot_pointer(sim: PacketSim, magnet_sweep_cooldown: float) -> void:
	var hottest: GraphState.GraphNodeData = null
	var best_heat: float = -1.0
	for n: GraphState.GraphNodeData in sim.state.nodes:
		if n.kind != GraphState.NodeKind.ROUTER and n.kind != GraphState.NodeKind.FIREWALL and n.kind != GraphState.NodeKind.SANDBOX:
			continue
		var ratio: float = n.get_heat_ratio()
		if not n.is_overheated and ratio <= HOVER_HEAT_THRESHOLD:
			continue
		if hottest == null:
			hottest = n
			best_heat = ratio
		elif n.is_overheated and not hottest.is_overheated:
			hottest = n
			best_heat = ratio
		elif n.is_overheated == hottest.is_overheated and ratio > best_heat:
			hottest = n
			best_heat = ratio

	if hottest != null:
		sim.set_pointer_position(hottest.position)
		return

	if sim.upgrades.has_cursor_magnet() and sim.upgrades.get_auto_sniffer_chance() < 1.0 and magnet_sweep_cooldown <= 0.0:
		var anomaly_pkt: GraphState.PacketData = _find_clickable_anomaly(sim)
		if anomaly_pkt != null:
			sim.set_pointer_position(sim.state.get_packet_world_position(anomaly_pkt))
			return

	sim.clear_hover()


func _find_urgent_virus(sim: PacketSim) -> GraphState.PacketData:
	var best_pkt: GraphState.PacketData = null
	var best_score: float = -1.0
	for pkt: GraphState.PacketData in sim.state.packets:
		if pkt.kind != GraphState.PacketKind.CORRUPTED:
			continue
		var edge: GraphState.GraphEdgeData = sim.state.get_edge(pkt.edge_id)
		var score: float = pkt.progress
		if edge != null and edge.to_node_id == "sink_1":
			score += 2.0
		if score > best_score:
			best_score = score
			best_pkt = pkt
	return best_pkt


func _find_clickable_anomaly(sim: PacketSim) -> GraphState.PacketData:
	var best_pkt: GraphState.PacketData = null
	var best_progress: float = -1.0
	for pkt: GraphState.PacketData in sim.state.packets:
		if pkt.kind != GraphState.PacketKind.ANOMALY:
			continue
		if pkt.progress < 0.10:
			continue
		if pkt.progress > best_progress:
			best_progress = pkt.progress
			best_pkt = pkt
	return best_pkt


func _pick_best_upgrade(sim: PacketSim, all_defs: Array[Upgrades.UpgradeDef]) -> String:
	var available: float = sim.state.total_bytes
	if sim.upgrades.can_purchase("system_singularity", available):
		return "system_singularity"

	var base_bps: float = _estimate_bps(sim, "")
	var best_id: String = ""
	var best_roi: float = -INF
	var best_cost: float = INF

	for def: Upgrades.UpgradeDef in all_defs:
		if def.is_win_condition:
			continue
		if not sim.upgrades.can_purchase(def.id, available):
			continue
		var cost: float = sim.upgrades.get_next_cost(def.id)
		if cost <= 0.0:
			continue
		var next_bps: float = _estimate_bps(sim, def.id)
		var roi: float = (next_bps - base_bps) / cost
		if best_id.is_empty():
			best_id = def.id
			best_roi = roi
			best_cost = cost
		elif roi > best_roi + ROI_EPSILON:
			best_id = def.id
			best_roi = roi
			best_cost = cost
		elif absf(roi - best_roi) <= ROI_EPSILON and cost < best_cost:
			best_id = def.id
			best_roi = roi
			best_cost = cost

	return best_id


func _estimate_bps(sim: PacketSim, next_upgrade_id: String) -> float:
	var upg: Upgrades = sim.upgrades
	var lv_clock: int = upg.get_level("packet_clock") + (1 if next_upgrade_id == "packet_clock" else 0)
	var lv_comp: int = upg.get_level("payload_compression") + (1 if next_upgrade_id == "payload_compression" else 0)
	var lv_fiber: int = upg.get_level("fiber_lines") + (1 if next_upgrade_id == "fiber_lines" else 0)
	var lv_mux: int = upg.get_level("burst_mux") + (1 if next_upgrade_id == "burst_mux" else 0)
	var lv_fins: int = upg.get_level("heatsink_fins") + (1 if next_upgrade_id == "heatsink_fins" else 0)
	var lv_vents: int = upg.get_level("active_vents") + (1 if next_upgrade_id == "active_vents" else 0)
	var lv_buf: int = upg.get_level("thermal_buffer") + (1 if next_upgrade_id == "thermal_buffer" else 0)
	var lv_cryo: int = upg.get_level("cryo_coolant") + (1 if next_upgrade_id == "cryo_coolant" else 0)
	var lv_scan: int = upg.get_level("anomaly_scanner") + (1 if next_upgrade_id == "anomaly_scanner" else 0)
	var lv_harm: int = upg.get_level("harmonic_burst") + (1 if next_upgrade_id == "harmonic_burst" else 0)
	var lv_sniff: int = upg.get_level("auto_sniffer") + (1 if next_upgrade_id == "auto_sniffer" else 0)
	var has_magnet: bool = upg.has_cursor_magnet() or next_upgrade_id == "cursor_magnet"
	var has_fw: bool = upg.has_firewall() or next_upgrade_id == "deploy_firewall"
	var has_reclaim: bool = upg.has_packet_reclamation() or next_upgrade_id == "packet_reclamation"
	var has_cap: bool = upg.has_thermal_capacitor() or next_upgrade_id == "thermal_capacitor"
	var has_sbx: bool = upg.has_sandbox() or next_upgrade_id == "deploy_sandbox"
	var has_distill: bool = upg.has_model_distillation() or next_upgrade_id == "model_distillation"
	var has_bounty: bool = upg.has_adversarial_bounty() or next_upgrade_id == "adversarial_bounty"

	var has_gen_2: bool = sim.state.get_node("gen_2") != null or next_upgrade_id == "deploy_gen_2"
	var has_rtr_2: bool = sim.state.get_node("router_2") != null or next_upgrade_id == "deploy_router_2"
	var has_clr_1: bool = sim.state.get_node("cooler_1") != null or next_upgrade_id == "deploy_cooler_1"
	var has_clr_2: bool = sim.state.get_node("cooler_2") != null or next_upgrade_id == "deploy_cooler_2"

	var num_gens: float = 2.0 if has_gen_2 else 1.0
	var num_routers: float = 2.0 if has_rtr_2 else 1.0

	var spawn_mult: float = 1.0 + 0.25 * float(lv_clock)
	var value_mult: float = pow(1.50, float(lv_comp))
	var speed_mult: float = 1.0 + 0.25 * float(lv_fiber)
	var double_chance: float = minf(0.85, 0.15 * float(lv_mux))
	var burst_mult: float = 2.0 if lv_mux <= 1 else 2.0 * pow(1.28, float(lv_mux - 1))
	var expected_pkt_mult: float = (1.0 - double_chance) + double_chance * burst_mult

	var passive_mult: float = 1.0 + 0.22 * float(lv_fins)
	var hover_mult: float = 1.0 + 0.28 * float(lv_vents)
	var cooler_mult: float = 1.0 + 0.25 * float(lv_cryo)
	var heat_per_pkt_mult: float = maxf(0.65, 1.0 - 0.04 * float(lv_cryo))
	var thermal_load_mult: float = 1.0 + 0.08 * float(lv_comp) + 0.06 * float(lv_mux)
	var max_heat_bonus: float = 25.0 * float(lv_buf)

	var base_spawn_rate: float = 1.5 * num_gens * spawn_mult
	var num_ingress_edges: float = 1.0 + (1.0 if has_gen_2 else 0.0) + (1.0 if has_rtr_2 else 0.0)
	var edge_cap_rate: float = num_ingress_edges * 12.0 * 0.45 * speed_mult
	var raw_rate: float = minf(base_spawn_rate, edge_cap_rate)

	# Act 2 virus rate
	var virus_rate: float = (raw_rate * PacketSim.CORRUPTED_PACKET_CHANCE) if sim.state.act2_unlocked else 0.0
	var non_virus_rate: float = maxf(0.0, raw_rate - virus_rate)

	# Thermal throttle factor (routers + inline firewall heat load)
	var fw_heat_load: float = (virus_rate * 34.0 * heat_per_pkt_mult * (1.0 + 0.08 * float(lv_comp))) if has_fw else 0.0
	var heat_in_per_sec: float = raw_rate * 12.0 * heat_per_pkt_mult * thermal_load_mult + fw_heat_load * 0.45
	var passive_cool: float = (num_routers + (1.0 if has_fw else 0.0)) * 10.0 * passive_mult
	var cooler_cool: float = ((16.0 if has_clr_1 else 0.0) + (16.0 if has_clr_2 else 0.0)) * cooler_mult
	var hover_cool: float = 38.0 * hover_mult
	var total_cool_capacity: float = passive_cool + cooler_cool + hover_cool

	var thermal_factor: float = 1.0
	if heat_in_per_sec > passive_cool + cooler_cool:
		if heat_in_per_sec <= total_cool_capacity:
			thermal_factor = 0.90 + 0.08 * clampf((total_cool_capacity - heat_in_per_sec) / maxf(1.0, hover_cool), 0.0, 1.0)
		else:
			var excess_ratio: float = clampf((heat_in_per_sec - total_cool_capacity) / maxf(1.0, heat_in_per_sec), 0.0, 1.0)
			thermal_factor = lerpf(0.85, PacketSim.OVERHEAT_SPEED_MULTIPLIER, excess_ratio)
	var buffer_factor: float = 1.0 + 0.015 * (max_heat_bonus / 25.0)
	var eff_non_virus: float = non_virus_rate * minf(1.0, thermal_factor * buffer_factor)
	var eff_virus_rate: float = virus_rate * minf(1.0, thermal_factor * buffer_factor)

	# Anomaly spawn probability matching GraphNodeData (chance=0.12, pity=9)
	var eff_chance: float = minf(0.65, 0.12 + 0.05 * float(lv_scan))
	var eff_pity: int = maxi(2, 9 - mini(6, lv_scan))
	var mean_gap: float = (1.0 - pow(1.0 - eff_chance, float(eff_pity))) / maxf(0.01, eff_chance)
	var anomaly_frac: float = clampf(1.0 / (mean_gap + 1.0), eff_chance, 1.0)
	var anomaly_rate: float = eff_non_virus * anomaly_frac

	# Human click cap (1 click / 1.5s = 0.667 clicks/s) shared between virus purge and anomalies
	var click_cap: float = 1.0 / HUMAN_CLICK_COOLDOWN
	var leaked_virus_rate: float = 0.0
	var purged_virus_rate: float = eff_virus_rate
	var remaining_clicks: float = click_cap
	if sim.state.act2_unlocked and not has_fw:
		var manual_purge: float = minf(eff_virus_rate, click_cap)
		leaked_virus_rate = maxf(0.0, eff_virus_rate - manual_purge)
		purged_virus_rate = manual_purge
		remaining_clicks = maxf(0.0, click_cap - manual_purge)

	# Anomaly capture ladder: Auto-Sniffer -> Cursor Magnet -> Manual click cap
	var sniff_chance: float = clampf(0.25 * float(lv_sniff), 0.0, 1.0)
	var sniffed_rate: float = anomaly_rate * sniff_chance
	var unsniffed_rate: float = anomaly_rate - sniffed_rate
	var magnet_rate: float = minf(unsniffed_rate, 3.0) if has_magnet else 0.0
	var manual_anom_rate: float = 0.0 if has_magnet else minf(unsniffed_rate, remaining_clicks)
	var harvested_anom_rate: float = sniffed_rate + magnet_rate + manual_anom_rate
	var delivered_rate: float = maxf(0.0, eff_non_virus - harvested_anom_rate)

	# Virus breach throttle penalty (-50% for 5s per leak)
	var leak_duty: float = clampf(leaked_virus_rate * PacketSim.VIRUS_THROTTLE_DURATION, 0.0, 1.0)
	var virus_throttle_factor: float = 1.0 - 0.50 * leak_duty

	var base_pkt_bytes: float = 10.0 * value_mult * expected_pkt_mult
	var harm_mult: float = 5.0 * pow(1.23, float(lv_harm))
	var reclaim_bps: float = (purged_virus_rate * base_pkt_bytes * PacketSim.RECLAMATION_MULTIPLIER) if has_reclaim else 0.0
	var total_bps: float = (delivered_rate * base_pkt_bytes) + (harvested_anom_rate * base_pkt_bytes * harm_mult) + reclaim_bps

	var act3_mult: float = 1.0
	if sim.state.act3_unlocked:
		if not has_sbx:
			# Average hijack siphon before Sandbox
			act3_mult *= 0.90
		if has_distill:
			# 6s 2.5x Overclock every 18s (+50% avg throughput!)
			act3_mult *= 1.50
		if has_bounty:
			# 15s bounty every ~46s (+32% avg effective BPS!)
			act3_mult *= 1.32
	if has_cap:
		act3_mult *= 1.12

	return total_bps * virus_throttle_factor * act3_mult


func _format_time(seconds: float) -> String:
	var mins: int = int(floor(seconds / 60.0))
	var secs: float = seconds - float(mins * 60)
	return "%02d:%04.1f" % [mins, secs]


func _format_time_short(seconds: float) -> String:
	var mins: int = int(floor(seconds / 60.0))
	var secs: int = int(floor(seconds)) % 60
	return "%02d:%02d" % [mins, secs]


func _format_bps(bps: float) -> String:
	if bps >= 1.0e12:
		return "%.2f TB/s" % (bps / 1.0e12)
	if bps >= 1.0e9:
		return "%.2f GB/s" % (bps / 1.0e9)
	if bps >= 1.0e6:
		return "%.2f MB/s" % (bps / 1.0e6)
	if bps >= 1.0e3:
		return "%.2f KB/s" % (bps / 1.0e3)
	return "%.1f B/s" % bps


func _expect(condition: bool, message: String) -> void:
	if not condition:
		printerr("ERROR: Assertion failed: %s" % message)
		_failures += 1
