extends SceneTree
## On a tall screen a tap on a picture chooses that kingdom at once: Start
## match begins with it, and an online room hears of it.

const MENU := "res://scenes/ui/main_menu.tscn"
const SIZE := Vector2i(844, 651)

var _failures: Array[String] = []


class Room extends Node:
	signal status_changed(state: String, text: String)
	signal room_changed()
	var state: String = "lobby"
	var status_text: String = ""
	var room_code: String = "TEST23"
	var room_host: bool = false
	var room_players: int = 2
	var room_civilizations: Array[int] = [0, 1]
	var match_map_archetype: int = 1
	var heard: Array[int] = []
	var started: int = 0

	func set_room_civilization(id: int) -> bool:
		heard.append(id)
		return true

	func start_hosted_match() -> bool:
		started += 1
		return true


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var manager: Node = root.get_node("GameManager")
	manager.set("audio_enabled", false)
	manager.set("guided_opening_enabled", false)
	manager.set("selected_civilization", 0)
	root.get_node("AudioManager").call("set_all_enabled", false)
	root.size = SIZE
	root.content_scale_size = SIZE
	await _online(manager)
	await _solo(manager)
	for failure: String in _failures:
		push_error("[FAIL] kingdom_page: " + failure)
	if _failures.is_empty():
		print("[PASS] kingdom_page: one tap chooses in solo and in a room, no page and no confirmation, Start match begins with it")
	quit(0 if _failures.is_empty() else 1)


func _online(manager: Node) -> void:
	var menu: Control = (load(MENU) as PackedScene).instantiate()
	root.add_child(menu)
	var room := Room.new()
	root.add_child(room)
	menu.set("_session", room)
	menu.call("_on_room_changed")
	await _settle()
	var cards: Array = menu.get("_kingdom_cards")
	_expect(menu.get("_open_layout") and cards[1].is_visible_in_tree() and cards[1].button_pressed, "the guest sees his own kingdom chosen, not the host's")
	await _tap(cards[2])
	_expect(room.heard == [2] and cards[2].button_pressed and not cards[1].button_pressed, "one tap tells the room and shows at once: %s" % [room.heard])
	_expect(manager.get("selected_civilization") == 2 and room.room_civilizations == [0, 2], "only the guest's own kingdom changes")
	_expect((menu.get("_map_buttons") as Array).all(func(button: Button) -> bool: return button.disabled), "the host's map stays the host's")
	room.room_host = true
	menu.call("_on_room_changed")
	await _settle()
	await _tap(menu.get("start_button"))
	_expect(room.started == 1, "the host starts the room")
	menu.call("_on_network_status_changed", "loading", "Opponent found")
	await _tap(cards[1])
	_expect(room.heard == [2], "a match that loads keeps its kingdoms")
	menu.free()
	room.free()


func _solo(manager: Node) -> void:
	manager.set("selected_civilization", 0)
	var menu: Control = (load(MENU) as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	menu.call("_open_new_game", "solo")
	await _settle()
	var cards: Array = menu.get("_kingdom_cards")
	for id: int in [2, 1, 1]:
		await _tap(cards[id])
		_expect(manager.get("selected_civilization") == id and cards[id].button_pressed, "a tap on picture %d chooses it" % id)
		_expect(menu.get("_civilization_picker") == null, "without another page")
		_expect((menu.get("_kingdom_signature") as Label).text == str(CivilizationData.get_definition(id).signature), "its words stand below")
	_expect(cards[1].get("_hop") != null, "the hero answers the tap")
	manager.set("reduced_motion", true)
	await _tap(cards[0])
	_expect(cards[0].button_pressed and cards[0].get("_hop") == null, "with reduced motion he stands still")
	await _tap(cards[1])
	await _tap((menu.get("_map_buttons") as Array)[3])
	_expect(manager.get("selected_map_archetype") == 3, "one tap chooses the map style")
	await _tap(menu.get("start_button"))
	for frame: int in 900:
		if current_scene != null and current_scene != menu and manager.get("current_state") == 2:
			break
		await process_frame
	_expect(manager.get("current_state") == 2 and manager.call("get_player_civilization", 0) == 1, "Start match begins with the chosen kingdom")


func _tap(target: Control) -> void:
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = root.get_final_transform() * target.get_global_rect().get_center()
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await _settle()


func _settle() -> void:
	for frame: int in 6:
		await process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
