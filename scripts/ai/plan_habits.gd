extends RefCounted
## What the rival does with the plans (Plans): which one it takes. What a
## rival with Raiders rides at is in Raiders.

## Seat to plans ("raiders", "raiders+guardians"), for tools that measure one
## plan against the other.
static var forced: Dictionary[int, String] = {}

## With less than this share of what he knows of a builder is behind, with more
## than the second a raider is ahead.
const BEHIND_SHARE: float = 0.8
const AHEAD_SHARE: float = 1.25


## The Mason and everybody who opens with two Town Centers settle, as does a
## beginner's rival. The others raid. In the third age whoever can hold the Sacred
## Site, and would not rather end it, becomes its Guardian; the others besiege.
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
			return "guardians" if _guards(ai, settles) else "besiegers"
	return ""


static func _guards(ai: AIController, settles: bool) -> bool:
	if not ai._plan.is_active():
		return settles
	var site: Node2D = ai._get_sacred_site()
	var owner: int = int(site.owning_player) if site != null else -1
	if site == null or owner == ai.enemy_id or ai._momentum.is_finishing():
		return false
	var own: float = ai._evaluate_units_strength(ai._get_fighting_units())
	var theirs: float = ai._war.known_strength()
	if settles:
		return own >= theirs * BEHIND_SHARE
	return owner == ai.player_id and own < theirs * AHEAD_SHARE


static func is_raider(ai: AIController) -> bool:
	return GameManager.has_research(ai.player_id, "plan_raiders")
