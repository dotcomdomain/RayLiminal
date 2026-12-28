extends Control

const SURFACE := Vector2i(960, 540)
const NAMES := ["Project files", "Workspace", "Activity"]
const TINTS := [Color("#8dbdff"), Color("#83e3bb"), Color("#f5bd8f")]

var panel_index := 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_inside_tree():
		get_viewport().render_target_update_mode = SubViewport.UPDATE_ONCE
		queue_redraw()


func _draw() -> void:
	var style := (panel_index + 1) % TINTS.size()
	var accent: Color = TINTS[style]
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, SURFACE), Color("#111b2b"))
	draw_rect(Rect2(0, 0, 960, 66), Color("#1e2c40"))
	draw_circle(Vector2(34, 34), 6, accent)
	draw_string(font, Vector2(55, 44), tr(NAMES[style]), HORIZONTAL_ALIGNMENT_LEFT, -1, 25, Color("#edf5ff"))
	draw_string(font, Vector2(810, 42), tr("DEMO"), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, accent)
	match style:
		0:
			_draw_files(font, accent)
		1:
			_draw_editor(font, accent)
		2:
			_draw_activity(font, accent)
	draw_rect(Rect2(1, 1, 958, 538), accent.darkened(0.42), false, 2)


func _draw_files(font: Font, accent: Color) -> void:
	draw_string(font, Vector2(40, 130), tr("Spatial workspace"), HORIZONTAL_ALIGNMENT_LEFT, -1, 36)
	var files := ["layouts", "captures", "device profiles"]
	for i in range(files.size()):
		var y := 162 + i * 102
		draw_rect(Rect2(40, y, 880, 82), Color("#1c2a3e"))
		draw_rect(Rect2(66, y + 29, 30, 23), accent)
		draw_string(font, Vector2(125, y + 51), tr(files[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 27)


func _draw_editor(font: Font, accent: Color) -> void:
	draw_string(font, Vector2(40, 137), tr("Spatial workspace"), HORIZONTAL_ALIGNMENT_LEFT, -1, 38)
	draw_string(font, Vector2(40, 188), tr("Drag to look left and right"), HORIZONTAL_ALIGNMENT_LEFT, -1, 27, Color("#b1c3da"))
	for i in range(3):
		var x := 40 + i * 300
		draw_rect(Rect2(x, 242, 280, 164), Color("#202f42"))
		draw_rect(Rect2(x + 24, 271, 232, 94), accent.darkened(0.60 if i == 1 else 0.77))
		draw_string(font, Vector2(x + 24, 393), tr(["Left", "Center", "Right"][i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 22)


func _draw_activity(font: Font, accent: Color) -> void:
	draw_string(font, Vector2(40, 135), tr("Display status"), HORIZONTAL_ALIGNMENT_LEFT, -1, 38)
	var items := ["Pose source     Simulation", "Spatial layout", "Output             Preview window"]
	for i in range(items.size()):
		var y := 169 + i * 106
		draw_rect(Rect2(40, y, 880, 85), Color("#222d3e"))
		draw_circle(Vector2(75, y + 44), 6, accent)
		draw_string(font, Vector2(110, y + 54), tr(items[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 27)
