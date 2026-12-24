extends RefCounted
## The clip after a match: a video the page lays over the game, and the picture
## it ends on, which stands behind the results card. The page only has a clip
## when it was fetched during the match. The game never waits for one.

const PICTURE_DIR := "res://assets/ui/cinema/"
const SOUND_DIR := "res://assets/audio/cinema/"
const VICTORIES: Array[String] = ["victory_blue", "victory_red", "victory_green"]  # by kingdom
const SOUNDS := {"victory_blue": "cinema_victory_blue", "victory_red": "cinema_victory_blue", "victory_green": "cinema_victory_green", "defeat": "cinema_defeat"}

## What shows the clips: the page's PocketCinema, or a stand-in for a test.
static var stage: Variant = null
static var _callback: JavaScriptObject


static func name_for(victory: bool) -> String:
	return VICTORIES[clampi(GameManager.get_player_civilization(0), 0, 2)] if victory else "defeat"


static func picture(clip: String) -> Texture2D:
	return load(PICTURE_DIR + clip + ".webp")


static func sound(clip: String) -> AudioStream:
	return load(SOUND_DIR + str(SOUNDS[clip]) + ".ogg")


## Play has begun: the page fetches the two clips this match can end with.
static func prepare() -> void:
	if not GameManager.reduced_motion and _find_stage() != null:
		stage.prepareMatch(_file(name_for(true)), _file(name_for(false)))


static func is_ready(clip: String) -> bool:
	return not GameManager.reduced_motion and _find_stage() != null and bool(stage.matchReady(_file(clip)))


## `tell` hears "playing" with the first picture, then "ended" or "failed".
static func play(clip: String, tell: Callable) -> bool:
	if not is_ready(clip):
		return false
	if not stage is JavaScriptObject:
		return bool(stage.playMatch(_file(clip), tell))
	# JavaScript callbacks must stay referenced while the page may call them.
	_callback = JavaScriptBridge.create_callback(func(arguments: Array) -> void:
		if tell.is_valid():
			tell.call(str(arguments[0]))
	)
	return bool(stage.playMatch(_file(clip), _callback))


## The same picture is on the screen now, or the player has seen enough.
static func end() -> void:
	if stage != null:
		stage.endMatch()


static func _file(clip: String) -> String:
	return "cinema_%s.mp4" % clip


static func _find_stage() -> Variant:
	if stage == null and OS.has_feature("web"):
		stage = JavaScriptBridge.get_interface("PocketCinema")
	return stage
