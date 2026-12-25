extends "res://tools/deck_fixture.gd"
## The zoom chosen with two fingers is there again in the next match, on phones
## and on large screens apart. Without one a large screen shows more of the map.

const PHONE := Vector2i(844, 390)
const DUO := Vector2i(844, 651)


func run_cases() -> void:
	case_name = "deck_liked_zoom"
	await _again(DUO)
	expect(map.camera.zoom.x <= 0.701, "an opened Duo starts at %s" % map.camera.zoom.x)
	_pinch(60.0, 60.0)
	expect(GameManager.liked_zooms.is_empty(), "a zoom nobody chose is kept: %s" % GameManager.liked_zooms)
	_pinch(60.0, 90.0)
	var duo: float = map.camera.zoom.x
	expect(duo > 0.75, "the pinch did nothing: %s" % duo)
	await _again(PHONE)
	var usual: float = map.camera.zoom.x
	expect(absf(usual - duo) > 0.02, "a phone takes the zoom of the large screen")
	_pinch(90.0, 70.0)
	var phone: float = map.camera.zoom.x
	expect(phone < usual, "the pinch did nothing: %s" % phone)
	GameManager.liked_zooms.clear()
	GameManager._load_preferences()
	await _again(DUO)
	expect(is_equal_approx(snappedf(map.camera.zoom.x, 0.001), snappedf(duo, 0.001)), "the Duo starts at %s, he chose %s" % [map.camera.zoom.x, duo])
	await _again(PHONE)
	expect(is_equal_approx(snappedf(map.camera.zoom.x, 0.001), snappedf(phone, 0.001)), "the phone starts at %s, he chose %s" % [map.camera.zoom.x, phone])
	var on_screen: Vector2 = screen_of(tc.global_position)
	expect(get_viewport().get_visible_rect().has_point(on_screen), "the town is not in view at the start: %s" % on_screen)


## A new match on this screen.
func _again(size: Vector2i) -> void:
	main.free()
	await get_tree().process_frame
	screen = size
	expect(await boot(), "no match")
	await wait(0.3)


func _pinch(from: float, to: float) -> void:
	var middle: Vector2 = get_viewport().get_visible_rect().size * 0.5
	for finger: int in 2:
		touch(finger, middle + Vector2(from * (finger * 2 - 1), 0), true)
	for part: int in 6:
		for finger: int in 2:
			var way: float = finger * 2 - 1
			move(finger, middle + Vector2(lerpf(from, to, part / 6.0) * way, 0), middle + Vector2(lerpf(from, to, (part + 1) / 6.0) * way, 0))
	for finger: int in 2:
		touch(finger, middle + Vector2(to * (finger * 2 - 1), 0), false)
