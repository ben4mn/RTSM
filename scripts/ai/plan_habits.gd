extends RefCounted
## What the rival does with the plans (Plans): which one it takes. What a
## rival with Raiders rides at is in Raiders.

## Seat to plans ("raiders", "raiders+guardians"), for tools that measure one
## plan against the other.
static var forced: Dictionary[int, String] = {}


## The Mason and everybody who opens with two Town Centers settle, as does a
## beginner's rival. The others raid. In the third age settlers guard the
## Sacred Site and raiders besiege.
static func choice(ai: AIController) -> String:
	var age: int = GameManager.get_player_age(ai.player_id) + 1
	for plan: String in forced.get(ai.player_id, "").split("+"):
		if plan in TechData.AGE_PLANS.get(age, []):
			return plan
	var settles: bool = ai.get_opening_strategy() in ["two_tc_boom", "adaptive"]
	match age:
		2:
			return "settlers" if settles else "raiders"
		3:
			return "guardians" if settles else "besiegers"
	return ""


static func is_raider(ai: AIController) -> bool:
	return GameManager.has_research(ai.player_id, "plan_raiders")
