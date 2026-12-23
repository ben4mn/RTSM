class_name TownStrip
extends DeckPanel
## Stocks with their workers, Homes and Age. Orders go to `town:*`.

const PLACES: Dictionary[StringName, String] = {
	&"town:food": "food", &"town:wood": "wood", &"town:gold": "gold", &"town:homes": "homes", &"town:age": "age",
}


func build() -> void:
	for id: StringName in PLACES:
		var icon: String = {&"town:homes": "population", &"town:age": "age_up"}.get(id, PLACES[id])
		add_card(id, {"layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon(icon), "tooltip_text": PLACES[id].capitalize()})


func layout(geo: Dictionary) -> void:
	place(geo["strip"])
	for id: StringName in PLACES:
		cards[id].place(geo[PLACES[id]])


func refresh(snapshot: Dictionary) -> void:
	var stocks: Dictionary = snapshot.get("resources", {})
	var workers: Dictionary = snapshot.get("workers", {})
	for kind: String in ["food", "wood", "gold"]:
		var card: DeckCard = cards[StringName("town:" + kind)]
		card.caption = str(int(stocks.get(kind, 0)))
		card.note = str(int(workers.get(kind, 0)))
		card.accessibility_name = "%s %s, villagers %s" % [kind.capitalize(), card.caption, card.note]
	cards[&"town:homes"].caption = "%d/%d" % [snapshot.get("population", 0), snapshot.get("population_cap", 0)]
	cards[&"town:homes"].accessibility_name = "Homes " + cards[&"town:homes"].caption
	cards[&"town:age"].caption = ["", "I", "II", "III"][clampi(snapshot.get("age", 1), 0, 3)]
	cards[&"town:age"].note = "Age"
	cards[&"town:age"].accessibility_name = "Age " + cards[&"town:age"].caption
