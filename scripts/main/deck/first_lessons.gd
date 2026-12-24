class_name FirstLessons
extends RefCounted
## Things worth knowing after the guided start. Each is told once in a
## player's life (SPEND a few times), when it is of use and nobody is fighting. `next()` is a pure
## rule. The ones still to come are kept in GameManager.lessons_left.

const AGE := "age"
const ANSWER := "answer"
const CAMP := "camp"
const HOUSE := "house"
const HURT := "hurt"
const SHRINE := "shrine"
const SITE := "site"
const SPEND := "spend"
## The most pressing first.
const ALL: Array[String] = [HURT, HOUSE, SITE, SHRINE, ANSWER, AGE, SPEND, CAMP]
const SPEND_TIMES := 4
const MIN_HURT := 2


## The lesson that fits now, {"id", "text", "target": the card to point at}, or {}.
## `facts`: hurt, squad_up, wake (seconds until the site wakes, INF when it does
## not sleep), hold (seconds to hold it), bar (the open one), answer {type, against,
## count}, house_due, shrine_full (its wood waits and nobody of yours is there), age_ready (Age II can be paid), age_name, age_brings, age_plans ("Raiders or Settlers"), spend {food, says, target} while food lies idle, walkers ("3 villagers" or "").
static func next(facts: Dictionary, left: Array[String]) -> Dictionary:
	for id: String in ALL:
		if id in left:
			var told: Dictionary = tell(id, facts)
			if not told.is_empty():
				return told
	return {}


## This lesson with the numbers of now, or {} when it is of no use now.
static func tell(id: String, facts: Dictionary) -> Dictionary:
	var text: String = ""
	var target: StringName = &""
	match id:
		HURT:
			if facts.get("hurt", 0) >= MIN_HURT:
				var up: bool = facts.get("squad_up", false)
				text = "%d soldiers are badly hurt. %s." % [facts["hurt"], "Tap Save hurt and they heal at home" if up else "Tap Army, then Save hurt"]
				target = &"army:hurt" if up else &"army:all"
		HOUSE:
			if facts.get("house_due", false) and facts.get("bar", &"") != &"build":
				text = "Tap Homes to build a House. Everyone needs a place to live."
				target = &"town:homes"
		SHRINE:
			if facts.get("shrine_full", false):
				text = "A shrine is full again. Send soldiers for its wood."
				target = &"army:all"
		SITE:
			var wake: float = facts.get("wake", INF)
			if wake > 0.0 and wake <= SacredChip.NEAR_SECONDS:
				text = "The Sacred Site opens soon. Hold its ring for %s to win." % SacredChip.clock(facts["hold"])
				target = &"field:sacred"
		ANSWER:
			var answer: Dictionary = facts.get("answer", {})
			if not answer.is_empty() and facts.get("bar", &"") != &"train":
				text = "They have %d %s. %s beat them: look in Train." % [answer["count"],
					DeckWords.units(answer["against"]) if answer["count"] > 1 else DeckWords.unit(answer["against"]), DeckWords.units(answer["type"])]
				target = &"pad:train"
		AGE:
			if facts.get("age_ready", false):
				var open: bool = facts.get("bar", &"") == &"upgrades"
				text = "Choose %s. Both bring %s." % [facts["age_plans"], facts["age_brings"]] if open else "Tap Age up for %s. It brings %s." % [facts["age_name"], facts["age_brings"]]
				target = &"upgrades:age" if open else &"town:age"
		SPEND:
			var spend: Dictionary = facts.get("spend", {})
			if not spend.is_empty():
				text = "%d food lies idle. %s" % [spend["food"], spend["says"]]
				target = spend["target"]
		CAMP:
			if facts.get("walkers", "") != "":
				text = "%s walk a long way. Tap Build, then Camp." % facts["walkers"]
				target = &"build:camp"
	return {} if text.is_empty() else {"id": id, "text": text, "target": target}
