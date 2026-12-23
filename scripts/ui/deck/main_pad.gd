class_name MainPad
extends DeckPanel
## The right thumb: Idle and X, See town or army and Army, Train and Build.

const PLACES: Dictionary[StringName, String] = {
	&"town:idle": "pad_idle", &"pad:back": "pad_back", &"pad:look": "pad_look",
	&"army:all": "pad_army", &"pad:train": "pad_train", &"pad:build": "pad_build",
}


func build() -> void:
	_add(&"town:idle", "Idle", "idle", "Next idle villager")
	_add(&"pad:back", "Unpick", "close", "Let go of what is picked")
	_add(&"pad:look", "See town", "view", "Show your town")
	var army: DeckCard = _add(&"army:all", "Army", "army", "Pick your fighters in view, hold for all")
	army.hold = DeckCard.Hold.ONCE
	army.draggable = true
	_add(&"pad:train", "Train", "population", "Train units")
	_add(&"pad:build", "Build", "build", "Build")


func layout(geo: Dictionary) -> void:
	place(geo["pad"])
	for id: StringName in PLACES:
		cards[id].place(geo[PLACES[id]])
	# A thumb that slips off Army inside the pad must not march everybody.
	cards[&"army:all"].drag_from = (geo["pad"] as Rect2).grow(TOUCH_MARGIN)


func refresh(snapshot: Dictionary) -> void:
	var picked: Dictionary = snapshot.get("selection", {})
	var soldiers: int = picked.get("fighters", 0)
	var idle: int = snapshot.get("idle", 0)
	cards[&"town:idle"].visible = idle > 0 and soldiers == 0
	cards[&"town:idle"].badge = str(idle)
	cards[&"pad:train"].dot = int((snapshot.get("town", {}) as Dictionary).get("idle_centers", 0)) > 0
	for bar: String in ["train", "build"]:
		cards[StringName("pad:" + bar)].fresh = (snapshot.get(bar, {}) as Dictionary).get("news", false)
	var back: DeckCard = cards[&"pad:back"]
	back.visible = deck.bar_name != &"" or bool(snapshot.get("placing", false)) or int(picked.get("count", 0)) > 0
	var says: String = "Close" if deck.bar_name != &"" else ("Cancel" if snapshot.get("placing", false) else "Unpick")
	if says != back.caption:
		# A tap meant for Close or Cancel must not unpick.
		back.caption = says
		back.cancel_press()
		back.ignore_presses(ControlDeck.BACK_GUARD_MSEC if says == "Unpick" else 0)
	back.accessibility_name = {"Close": "Close the bar", "Cancel": "Do not build"}.get(back.caption, "Let go of what is picked")
	var look: DeckCard = cards[&"pad:look"]
	look.visible = snapshot.get("look", "") != ""
	look.caption = "See army" if snapshot.get("look", "") == "army" else "See town"
	look.accessibility_name = "Show your army" if look.caption == "See army" else "Show your town"
	var fighters: int = snapshot.get("fighters", 0)
	var army: DeckCard = cards[&"army:all"]
	army.visible = fighters > 0
	var numbers: Dictionary = snapshot.get("army", {})
	army.badge = str(int(numbers.get("free", fighters)))
	army.look = DeckCard.Look.PICKED if numbers.get("whole", soldiers > 0) else DeckCard.Look.NORMAL


func _add(id: StringName, caption: String, icon: String, spoken: String) -> DeckCard:
	return add_card(id, {"caption": caption, "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon(icon),
		"accessibility_name": spoken, "tooltip_text": spoken})
