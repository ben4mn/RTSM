class_name FirstLessons
extends RefCounted
## Five things worth knowing after the guided start. Each is told once in a
## player's life, when it is of use and nobody is fighting. `next()` is a pure
## rule. The ones still to come are kept in GameManager.lessons_left.

const AGE := "age"
const ANSWER := "answer"
const CAMP := "camp"
const HURT := "hurt"
const SITE := "site"
## The most pressing first.
const ALL: Array[String] = [HURT, SITE, ANSWER, AGE, CAMP]
const MIN_HURT := 2


## The lesson that fits now, {"id", "text", "target": the card to point at}, or {}.
## `facts`: hurt, squad_up, wake (seconds until the site wakes, INF when it does
## not sleep), hold (seconds to hold it), bar (the open one), answer {type, against,
## count}, age_ready (Age II can be paid), age_name, age_brings, walkers ("3 cutters" or "").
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
				text = ("%d soldiers are badly hurt. %s and they heal at home." % [facts["hurt"], "Tap Save hurt" if up else "Tap Army, then Save hurt,"])
				target = &"army:hurt" if up else &"army:all"
		SITE:
			var wake: float = facts.get("wake", INF)
			if wake > 0.0 and wake <= SacredChip.NEAR_SECONDS:
				text = "The Sacred Site wakes soon. Hold its ring for %s and you win." % SacredChip.clock(facts["hold"])
				target = &"field:sacred"
		ANSWER:
			var answer: Dictionary = facts.get("answer", {})
			if not answer.is_empty() and facts.get("bar", &"") != &"train":
				text = "They have %d %s. %s beat them. Look for the star in Train." % [answer["count"],
					DeckWords.units(answer["against"], 1) if answer["count"] > 1 else DeckWords.unit(answer["against"], 1), DeckWords.units(answer["type"])]
				target = &"pad:train"
		AGE:
			if facts.get("age_ready", false) and facts.get("bar", &"") != &"upgrades":
				text = "You can pay for %s. Tap Age up. It brings %s." % [facts["age_name"], facts["age_brings"]]
				target = &"town:age"
		CAMP:
			if facts.get("walkers", "") != "":
				text = "%s walk a long way. Tap Build, then Camp, to help them." % facts["walkers"]
				target = &"build:camp"
	return {} if text.is_empty() else {"id": id, "text": text, "target": target}
