class_name MainPad
extends DeckPanel
## The right thumb: X over both columns, See town and Army, Train and Build.

const PLACES: Dictionary[StringName, String] = {
	&"pad:back": "pad_back", &"pad:look": "pad_look", &"army:all": "pad_army",
	&"pad:train": "pad_train", &"pad:build": "pad_build",
}
## The buttons around X are missed more often than X is meant.
const BACK_MARGIN := 16.0

## What only swallows a near miss of X, in the pad's own units.
var _fence: Array[Rect2] = []
var _ceiling: float = 0.0
## X only closes the bar now; else it lets go of people, with the bar if one is open.
var _closes: bool = false


func build() -> void:
	var back: DeckCard = _add(&"pad:back", "Close", "close", "Close the bar")
	back.layout = DeckCard.Layout.WIDE
	back.deaf_again_msec = ControlDeck.BACK_GUARD_MSEC
	_add(&"pad:look", "See town", "view", "Show your town")
	var army: DeckCard = _add(&"army:all", "Army", "army", "Pick your fighters in view, hold for all, pull down to fall back")
	army.hold = DeckCard.Hold.ONCE
	army.draggable = true
	army.pull = PullRules.new()
	army.draw_extra = SquadPad.draw_eye.bind(false)
	_add(&"pad:train", "Train", "population", "Train units")
	_add(&"pad:build", "Build", "build", "Build")


func layout(geo: Dictionary) -> void:
	place(geo["pad"])
	for id: StringName in PLACES:
		cards[id].place(geo[PLACES[id]])
	# A thumb that slips off Army inside the pad must not march everybody.
	cards[&"army:all"].drag_from = SquadPad.out_to_the_edge(geo["pad"], 1.0)
	_ceiling = (geo["minimap"] as Rect2).end.y + FieldMinimap.REACH - (geo["pad"] as Rect2).position.y


func refresh(snapshot: Dictionary) -> void:
	var picked: Dictionary = snapshot.get("selection", {})
	var soldiers: int = picked.get("fighters", 0)
	var count: int = picked.get("count", 0)
	cards[&"pad:train"].dot = int((snapshot.get("town", {}) as Dictionary).get("idle_centers", 0)) > 0
	for bar: String in ["train", "build"]:
		cards[StringName("pad:" + bar)].fresh = (snapshot.get(bar, {}) as Dictionary).get("news", false)
	var back: DeckCard = cards[&"pad:back"]
	back.visible = deck.bar_name != &"" or count > 0
	var closes: bool = deck.bar_name != &"" and (picked.get("kind", "") != "units" or not snapshot.get("calm", true))
	if _closes != closes:
		# The bar went by itself: a tap meant for Close must not let go of people.
		# After a tap on Close the deck takes the guard away again.
		_closes = closes
		back.cancel_press()
		back.ignore_presses(0 if _closes else ControlDeck.BACK_GUARD_MSEC)
	if back.visible:
		back.caption = "Close" if _closes else "%d picked" % count
		back.accessibility_name = "Close the bar" if _closes else "Let go of the %d picked" % count
	_fence.clear()
	if back.visible:
		var around: Rect2 = Rect2(back.position, back.size).grow(BACK_MARGIN)
		around.end.y = back.position.y + back.size.y + TOUCH_MARGIN
		var top: float = maxf(around.position.y, _ceiling)
		_fence.append(Rect2(around.position.x, top, around.size.x, around.end.y - top))
	var fighters: int = snapshot.get("fighters", 0)
	var army: DeckCard = cards[&"army:all"]
	army.visible = fighters > 0
	var numbers: Dictionary = snapshot.get("army", {})
	var sees: bool = numbers.get("eye", &"") == &"army:all"
	army.badge = SquadPad.share(numbers.get("picked" if sees else "would", fighters))
	SquadPad.set_eye(army, sees)
	army.look = DeckCard.Look.PICKED if sees or numbers.get("whole", soldiers > 0) else DeckCard.Look.NORMAL


func _has_point(point: Vector2) -> bool:
	return super(point) or _fence.any(func(rect: Rect2) -> bool: return rect.has_point(point))


func get_bounds() -> Array[Rect2]:
	var bounds: Array[Rect2] = super()
	if is_visible_in_tree():
		for rect: Rect2 in _fence:
			bounds.append(Rect2(global_position + rect.position, rect.size))
	return bounds


func _add(id: StringName, caption: String, icon: String, spoken: String) -> DeckCard:
	return add_card(id, {"caption": caption, "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon(icon),
		"accessibility_name": spoken, "tooltip_text": spoken})
