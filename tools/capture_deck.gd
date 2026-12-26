extends "res://tools/deck_fixture.gd"
## Pictures of the controls in every state, on an opened Duo and an iPhone, to
## look at by eye. Needs a display:
##   xvfb-run -a "$GODOT_BIN" --path . --rendering-method gl_compatibility res://tools/capture_deck.tscn -- --out=/tmp/deck

const T := UnitData.UnitType
const PHONES: Dictionary[String, Array] = {
	"duo": [Vector2i(844, 651), Vector4(0, 0, 0, 33)], "iphone": [Vector2i(848, 390), Vector4(60, 0, 60, 20)],
}

var _out: String = "/tmp/deck"
var _phone: String = ""


func run_cases() -> void:
	case_name = "capture_deck"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_out)
	map.fog_of_war.reveal_all()
	for phone: String in PHONES:
		_phone = phone
		get_window().size = PHONES[phone][0]
		await frames(4)
		var view: Vector2 = get_viewport().get_visible_rect().size
		var inset: Vector4 = PHONES[phone][1]
		main.hud.apply_mobile_layout(view, Rect2(inset.x, inset.y, view.x - inset.x - inset.z, view.y - inset.y - inset.w))
		await look_at_place(tc.global_position)
		await _states()


func _states() -> void:
	GameManager.players[0]["age"] = 1
	await _shoot("1_start")
	var men: Array = []
	for type: int in [T.INFANTRY, T.ARCHER, T.CAVALRY]:
		for index: int in 3:
			men.append(place(type, 0, tc.global_position + Vector2(-120 + index * 34, 90 + type * 22)))
	await _shoot("2_two_kinds")
	tap(&"army:all")
	await _shoot("3_picked")
	var ground: Vector2 = get_viewport().get_visible_rect().size * Vector2(0.74, 0.7)
	touch(0, ground, true)
	for part: int in 3:
		move(0, ground + Vector2(0, -20 * part), ground + Vector2(0, -20 * part - 20))
	await _picture("17_pull_up", 0.0)  # A slower stroke would only look round.
	touch(0, ground + Vector2(0, -60), false)
	map.selection_mgr.deselect_all()
	await _bar(&"train", "4_train")
	await _bar(&"build", "5_build")
	await _bar(&"upgrades", "6_plans")
	GameManager.players[0]["age"] = 2
	await _bar(&"train", "7_train_age2")
	await _bar(&"upgrades", "8_upgrades")
	GameManager.players[0]["age"] = 3
	await _bar(&"upgrades", "9_upgrades_age3")
	map.selection_mgr.select_single(tc)
	await _shoot("10_town_center")
	map.selection_mgr.deselect_all()
	deck.undo.push("Gold camp", INF, func() -> void: pass)
	var foes: Array = []
	for index: int in 4:
		foes.append(place(T.INFANTRY, 1, tc.global_position + Vector2(-60 + index * 30, 170)))
	for man: UnitBase in men.slice(0, 2):
		man.hp = 8
	await wait(1.5)
	await _shoot("11_raid")
	deck.undo.clear()
	main.deck_orders.set_process(false)
	for step: Array in [["12_lesson_army", "These Warriors are yours. Tap Army.", &"army:all"], ["13_lesson_camp", "3 villagers walk a long way. Tap Build, then Camp.", &"build:camp"]]:
		deck.refresh(deck.snapshot.merged({"start": {"text": step[1], "target": step[2], "button": "Skip", "quiet": true}}, true))
		deck.highlight(step[2])
		await _picture(step[0])
	deck.highlight(&"")
	for field: Dictionary in [{"raid": {"count": "5 enemies", "where": "at home"}, "bell": "hide"}, {"back": {"note": "to 15 soldiers"}, "bell": "work", "bell_now": false}]:
		var site: Dictionary = {"owner": 0, "phase": "contested", "remaining": 160.0, "total": 210.0, "wake_remaining": 0.0}
		deck.refresh(deck.snapshot.merged({"start": {}, "field": field.merged({"clock": "6:12", "sacred": site})}, true))
		await _picture("15_raid" if field.has("raid") else "16_back")
	await wait(0.5)
	main.deck_orders.set_process(true)
	main.deck_orders.refresh()
	main.hud._toggle_hotkey_panel()
	await _picture("14_guide")
	main.hud.close_secondary_surface()
	remove(men.filter(is_instance_valid) + foes.filter(is_instance_valid))
	await wait(2.5)


func _bar(bar: StringName, title: String) -> void:
	deck.close_bar()
	deck.open_by_button(bar, true)
	await _shoot(title)
	deck.close_bar()


func _shoot(title: String) -> void:
	main.deck_orders.refresh()
	await _picture(title)


func _picture(title: String, after: float = 0.4) -> void:
	await wait(after)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [_out, _phone, title])
