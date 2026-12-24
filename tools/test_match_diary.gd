extends "res://tools/deck_fixture.gd"
## The diary tells a match in a few words: every card, every finger on the map,
## who is picked, what the game says and how both sides stand.

const T := UnitData.UnitType

var _store: Node


func _init() -> void:
	case_name = "match_diary"


func run_cases() -> void:
	_store = get_node("/root/PlaytestDiagnostics")
	expect(main.has_node("MatchDiary"), "nobody writes a diary")
	for index: int in 3:
		place(T.INFANTRY, 0, tc.global_position + Vector2(140 + index * 30, 60))
	give(1000)
	await wait(0.4)
	tap(&"pad:train")
	await wait(0.4)
	tap(&"train:infantry")
	await wait(0.4)
	tap(&"army:all")
	await wait(0.4)
	var ground: Vector2 = open_ground()
	tap_at(ground)
	await wait(0.4)
	drag(Vector2(420, 200), Vector2(300, 190))
	touch(0, Vector2(300, 190), false)
	main.hud.deck.say("Nine march there.")
	await wait(MatchDiary.PAGE_MSEC / 1000.0 + 0.6)
	var diary: String = "; ".join(PackedStringArray(_store.get_report()["diary"]))
	for words: String in ["begin crownlands against", " card pad:train;", " card train:infantry;", " card army:all;", " picked 3 infantry;",
			" map march", " pan ", " says \"Nine march there.\"", " | me 1 ", " | foe 1 "]:
		expect(words in diary, "the diary does not tell '%s': %s" % [words, diary])
	GameManager.game_over.emit(1)
	await frames(2)
	expect("foe won: " in str(_store.get_report()["diary"][-1]), "the diary does not tell the end: %s" % [_store.get_report()["diary"][-1]])
