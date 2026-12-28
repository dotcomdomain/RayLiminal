extends RefCounted

const TEXT := Color("#e8edf2")
const SECONDARY := Color("#a9b8c7")
const MINT := Color("#36ecc7")
const CHROME := Color("#0d151e")


static func make() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 15
	theme.set_color(&"font_color", &"Label", TEXT)
	theme.set_color(&"font_color", &"Button", TEXT)
	theme.set_color(&"font_color", &"OptionButton", TEXT)
	theme.set_color(&"font_color", &"CheckButton", TEXT)
	theme.set_color(&"font_disabled_color", &"Button", SECONDARY.darkened(0.35))
	theme.set_type_variation(&"PrimaryButton", &"Button")
	theme.set_type_variation(&"QuietLabel", &"Label")
	theme.set_color(&"font_color", &"QuietLabel", SECONDARY)
	theme.set_font_size(&"font_size", &"QuietLabel", 13)

	var states := {
		&"normal": Color("#182530"),
		&"hover": Color("#233745"),
		&"pressed": Color("#24443f"),
		&"disabled": Color("#121c25"),
	}
	for type in [&"Button", &"OptionButton"]:
		for state in states:
			theme.set_stylebox(state, type, control_box(states[state]))
		var focus := control_box(Color.TRANSPARENT)
		focus.border_color = MINT
		focus.set_border_width_all(2)
		theme.set_stylebox(&"focus", type, focus)

	for state in [&"normal", &"hover", &"pressed"]:
		var color := MINT if state == &"normal" else MINT.lightened(0.18)
		theme.set_stylebox(state, &"PrimaryButton", control_box(color))
	for color_name in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color"]:
		theme.set_color(color_name, &"PrimaryButton", Color("#071914"))
	return theme


static func control_box(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	return box
