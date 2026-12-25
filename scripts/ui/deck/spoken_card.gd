class_name SpokenCard
extends RefCounted
## What a screen reader says after a card's name: its price, how many, how far.


static func describe(card: DeckCard) -> String:
	var parts := PackedStringArray()
	if card.note != "" and not card.accessibility_name.containsn(card.note):
		parts.append(card.note)
	for resource: String in card.cost:
		if int(card.cost[resource]) > 0:
			parts.append("%d %s" % [card.cost[resource], resource])
	if not card.missing.is_empty() and not card.cost.is_empty():
		parts.append("not enough " + " or ".join(PackedStringArray(card.missing.keys())))
	if card.need != "" and not card.accessibility_name.contains(card.need):
		parts.append(card.need)
	if card.badge.is_valid_int() and card.layout == DeckCard.Layout.PAD:
		parts.append(card.badge + (" soldier" if card.badge == "1" else " soldiers"))
	elif card.badge.is_valid_int() and card.layout == DeckCard.Layout.CARD:
		parts.append(card.badge + " in training")
	if card.coming > 0:
		parts.append("%d in training" % card.coming)
	if card.progress >= 0.0:
		parts.append("%d percent done" % roundi(card.progress * 100.0))
	return ", ".join(parts)


## Costs nothing while nobody listens.
static func tell_reader(panels: Array[DeckPanel]) -> void:
	if DisplayServer.accessibility_screen_reader_active() == 0:
		return
	for panel: DeckPanel in panels:
		if not panel.is_visible_in_tree():
			continue
		for card: DeckCard in panel.cards.values():
			if card.is_visible_in_tree():
				card.accessibility_description = describe(card)
