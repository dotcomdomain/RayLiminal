extends SceneTree

const DisplayPanels = preload("res://displays/display_panels.gd")
const Toolbar = preload("res://displays/glasses_controls.gd")
const Workspace = preload("res://spatial/spatial_workspace.gd")


class FakeDisplays extends DisplayPanels:
	var question := {}
	var answers: Array = []
	var news := ""
	var screens := false

	func pending_window_choice() -> Dictionary:
		return question

	func choose_app_window(id: int, token: String, window: String) -> void:
		answers.append([id, token, window])
		question = {}

	func output_status() -> String:
		return news

	func adds_screens() -> bool:
		return screens


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var displays := FakeDisplays.new()
	displays.workspace = Workspace.new()
	displays.panel_index = func() -> int: return -1
	displays.window_title = func(_id: int) -> String: return ""
	root.add_child(displays)
	root.add_child(displays.workspace)
	var toolbar := Toolbar.new()
	toolbar.adapter = displays
	root.add_child(toolbar)
	toolbar.set_deferred("size", Vector2(1920, 1080))

	displays.question = {"panel": 3, "token": "t", "heading": "Notice",
		"entries": [{"id": "continue", "label": "Continue", "translate": true}]}
	await process_frame
	await process_frame
	var asked: bool = toolbar.show_apps and toolbar.entries.size() == 2 and toolbar.app_rows.size() == 2
	toolbar.set_cursor(toolbar.app_rows[0].get_center())
	toolbar.click(MOUSE_BUTTON_LEFT, true)
	var answered := displays.answers == [[3, "t", "continue"]] and not toolbar.show_apps

	displays.news = "The app closed."
	await process_frame
	var readable := toolbar.message == "The app closed."

	var opened: Array = []
	displays.open_app_requested.connect(func(id: String, _label: String) -> void: opened.append(id))
	toolbar.fire_action(2)
	var launcher: bool = toolbar.show_apps and opened.is_empty()
	displays.screens = true
	toolbar.fire_action(2)
	toolbar.fire_action(2)
	var added := not toolbar.show_apps and opened == [displays.SCREEN, displays.SCREEN]

	var passed := asked and answered and readable and launcher and added
	print("Glasses toolbar questions and messages: ", "passed" if passed else [asked, answered, readable, launcher, added])
	quit(0 if passed else 1)
