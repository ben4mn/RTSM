class_name MainPad
extends DeckPanel
## The right thumb: Idle and X, Home and Army, Train and Build.

const PLACES: Dictionary[StringName, String] = {
	&"town:idle": "pad_idle", &"pad:back": "pad_back", &"pad:home": "pad_home",
	&"army:all": "pad_army", &"pad:train": "pad_train", &"pad:build": "pad_build",
}


func build() -> void:
	_add(&"town:idle", "Idle", "idle", "Next idle villager")
	_add(&"pad:back", "Back", "close", "Go back one step")
	_add(&"pad:home", "Home", "base", "Show your town")
	var army: DeckCard = _add(&"army:all", "Army", "army", "Pick your fighters")
	army.hold = DeckCard.Hold.ONCE
	army.draggable = true
	_add(&"pad:train", "Train", "population", "Train units")
	_add(&"pad:build", "Build", "build", "Build")


func layout(geo: Dictionary) -> void:
	place(geo["pad_area"])
	for id: StringName in PLACES:
		cards[id].place(geo[PLACES[id]])


func refresh(snapshot: Dictionary) -> void:
	var idle: int = snapshot.get("idle", 0)
	cards[&"town:idle"].visible = idle > 0
	cards[&"town:idle"].badge = str(idle)
	var picked: Dictionary = snapshot.get("selection", {})
	cards[&"pad:back"].visible = deck.bar_name != &"" or bool(snapshot.get("placing", false)) or int(picked.get("count", 0)) > 0
	var fighters: int = snapshot.get("fighters", 0)
	cards[&"army:all"].visible = fighters > 0
	cards[&"army:all"].badge = str(fighters)
	cards[&"army:all"].look = DeckCard.Look.LIT if int(picked.get("fighters", 0)) > 0 else DeckCard.Look.NORMAL


func _add(id: StringName, caption: String, icon: String, spoken: String) -> DeckCard:
	return add_card(id, {"caption": caption, "layout": DeckCard.Layout.PAD, "icon": CommandIcons.get_icon(icon),
		"accessibility_name": spoken, "tooltip_text": spoken})
