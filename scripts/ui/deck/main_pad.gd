class_name MainPad
extends DeckPanel
## The right thumb: X, See town or army and Army, Train and Build.

const PLACES: Dictionary[StringName, String] = {
	&"pad:back": "pad_back", &"pad:look": "pad_look", &"army:all": "pad_army",
	&"pad:train": "pad_train", &"pad:build": "pad_build",
}
## The buttons around X are missed more often than X is meant.
const BACK_MARGIN := 16.0

## What only swallows a near miss of X, in the pad's own units.
var _fence: Array[Rect2] = []
var _ceiling: float = 0.0


func build() -> void:
	_add(&"pad:back", "Unpick", "close", "Let go of what is picked").deaf_again_msec = ControlDeck.BACK_GUARD_MSEC
	_add(&"pad:look", "See town", "view", "Show your town")
	var army: DeckCard = _add(&"army:all", "Army", "army", "Pick your fighters in view, hold for all")
	army.hold = DeckCard.Hold.ONCE
	army.draggable = true
	army.pull = PullRules.new()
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
	cards[&"pad:train"].dot = int((snapshot.get("town", {}) as Dictionary).get("idle_centers", 0)) > 0
	for bar: String in ["train", "build"]:
		cards[StringName("pad:" + bar)].fresh = (snapshot.get(bar, {}) as Dictionary).get("news", false)
	var back: DeckCard = cards[&"pad:back"]
	back.visible = deck.bar_name != &"" or int(picked.get("count", 0)) > 0
	var says: String = "Close" if deck.bar_name != &"" else "Unpick"
	if says != back.caption:
		# A tap meant for Close must not unpick.
		back.caption = says
		back.cancel_press()
		back.ignore_presses(ControlDeck.BACK_GUARD_MSEC if says == "Unpick" else 0)
	_fence.clear()
	if back.visible:
		var around: Rect2 = Rect2(back.position, back.size).grow(BACK_MARGIN)
		if soldiers > 0:
			around = around.expand(Vector2(-TOUCH_MARGIN, back.position.y))
		around.end.y = back.position.y + back.size.y + TOUCH_MARGIN
		var top: float = maxf(around.position.y, _ceiling)
		_fence.append(Rect2(around.position.x, top, around.size.x, around.end.y - top))
	back.accessibility_name = "Close the bar" if back.caption == "Close" else "Let go of what is picked"
	var look: DeckCard = cards[&"pad:look"]
	look.visible = snapshot.get("look", "") != ""
	look.caption = "See army" if snapshot.get("look", "") == "army" else "See town"
	look.accessibility_name = "Show your army" if look.caption == "See army" else "Show your town"
	var fighters: int = snapshot.get("fighters", 0)
	var army: DeckCard = cards[&"army:all"]
	army.visible = fighters > 0
	var numbers: Dictionary = snapshot.get("army", {})
	# Everybody alive, wherever he stands: it only sinks when somebody falls.
	army.badge = str(int(numbers.get("all", fighters)))
	army.look = DeckCard.Look.PICKED if numbers.get("whole", soldiers > 0) else DeckCard.Look.NORMAL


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
