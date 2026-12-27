class_name VictoryModal
extends Control

signal reset_requested()

var _time_label: Label = null
var _packets_label: Label = null
var _peak_bps_label: Label = null
var _anomalies_label: Label = null
var _upgrades_label: Label = null
var _vented_label: Label = null


func setup() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 50

	var dim: ColorRect = ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.025, 0.05, 0.80)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(460.0, 340.0)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.055, 0.12, 0.98)
	sb.border_color = Color(1.0, 0.80, 0.25, 1.0)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 24.0
	sb.content_margin_bottom = 24.0
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title: Label = _make_label("SYSTEM SINGULARITY", 26, Color(1.0, 0.86, 0.34, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle: Label = _make_label("Network transcendence complete.", 14, Color(0.86, 0.62, 0.95, 0.95))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	var stats_box: VBoxContainer = VBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 6)
	vbox.add_child(stats_box)

	_time_label = _make_label("Elapsed Time: 00:00.0", 15, Color(0.95, 0.98, 1.0, 1.0))
	stats_box.add_child(_time_label)

	_packets_label = _make_label("Packets Delivered: 0", 14, Color(0.55, 0.95, 0.82, 1.0))
	stats_box.add_child(_packets_label)

	_peak_bps_label = _make_label("Peak Throughput: 0.0 B/s", 14, Color(0.45, 0.92, 1.0, 1.0))
	stats_box.add_child(_peak_bps_label)

	_anomalies_label = _make_label("Anomalies Harvested: 0", 14, Color(1.0, 0.78, 0.32, 1.0))
	stats_box.add_child(_anomalies_label)

	_upgrades_label = _make_label("Upgrades Installed: 0", 14, Color(0.82, 0.72, 1.0, 1.0))
	stats_box.add_child(_upgrades_label)

	_vented_label = _make_label("Total Heat Vented: 0", 14, Color(0.48, 0.96, 1.0, 1.0))
	stats_box.add_child(_vented_label)

	var reset_btn: Button = Button.new()
	reset_btn.text = "RESET RUN"
	reset_btn.custom_minimum_size = Vector2(200.0, 42.0)
	reset_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.add_theme_font_size_override("font_size", 15)
	var btn_sb: StyleBoxFlat = StyleBoxFlat.new()
	btn_sb.bg_color = Color(0.92, 0.68, 0.18, 1.0)
	btn_sb.border_color = Color(1.0, 0.94, 0.56, 1.0)
	btn_sb.set_border_width_all(2)
	btn_sb.set_corner_radius_all(8)
	reset_btn.add_theme_stylebox_override("normal", btn_sb)
	reset_btn.add_theme_stylebox_override("hover", btn_sb)
	reset_btn.add_theme_stylebox_override("pressed", btn_sb)
	reset_btn.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02, 1.0))
	reset_btn.pressed.connect(_on_reset_pressed)
	vbox.add_child(reset_btn)


func show_summary(state: GraphState) -> void:
	var mins: int = int(floor(state.victory_time / 60.0))
	var secs: float = state.victory_time - float(mins * 60)
	_time_label.text = "Elapsed Time: %02d:%04.1f" % [mins, secs]
	_packets_label.text = "Packets Delivered: %d" % state.total_packets_delivered
	_peak_bps_label.text = "Peak Throughput: %s" % _format_bps(state.peak_bytes_per_sec)
	_anomalies_label.text = "Anomalies Harvested: %d" % state.total_anomalies_clicked
	_upgrades_label.text = "Upgrades Installed: %d" % state.total_upgrades_purchased
	_vented_label.text = "Total Heat Vented: %d" % int(round(state.total_heat_vented))
	visible = true


func hide_modal() -> void:
	visible = false


func _on_reset_pressed() -> void:
	reset_requested.emit()


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _format_bps(value: float) -> String:
	if value >= 1.0e12:
		return "%.2f TB/s" % (value / 1.0e12)
	if value >= 1.0e9:
		return "%.2f GB/s" % (value / 1.0e9)
	if value >= 1.0e6:
		return "%.2f MB/s" % (value / 1.0e6)
	if value >= 1.0e3:
		return "%.2f KB/s" % (value / 1.0e3)
	return "%.1f B/s" % value
