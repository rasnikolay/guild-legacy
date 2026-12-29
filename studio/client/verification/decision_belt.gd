extends SceneTree

const Decisions := preload("res://r02/receipt/decisions.gd")
const Episodes := preload("res://r02/receipt/episodes.gd")
const Assistance := preload("res://r02/receipt/assistance.gd")


# Контакт из проверки arena/belt_tests.rs. Данные в клиенте проходят через JSON.
func _sample() -> Dictionary:
	return JSON.parse_string("""{"ticks":2701,"members":[
		{"hero_id":"1","name":"A","actor_id":0,"room":1,"blocked":33,"damage_taken":100},
		{"hero_id":"2","name":"B","actor_id":101,"room":1,"useful":{"cover":8},
		 "facts":{"secondary":"sunder","belt":[5,4,9,0,0],"guard_equipped":true,"sunder_equipped":true,
		 "best_guard":{"absorbed":2,"action_id":3,"blocked":3,"by_action_id":2,
		 "by_attack":"cover","hp_loss":1,"tick":26,"victim_id":"1"}}}]}""")


func _links(sample: Dictionary, earlier := false) -> bool:
	var links: Array[Dictionary] = []
	Decisions.cover_links("1", sample.members, sample.ticks, links, earlier)
	return (links.size() == 1 and links[0].author_id == "2" and links[0].hero_id == "1"
		and links[0].previous_room == (1 if earlier else 0))


func _contact(sample: Dictionary) -> Dictionary:
	var record := {"run_id":"8","attempt_id":"81","cycle":1,"battle":{"room":1,"ticks":sample.ticks},
		"members":sample.members}
	var view := {"run_id":"8","attempt_id":"81","cycle":1,"room":2,"battle":{"room":2},
		"members":[{"hero_id":"1","actor_id":0,"room":2},{"hero_id":"2","actor_id":101,"room":2}],
		"last_room":record}
	return Episodes.cover_contact(view, 1, "2")


func _earlier(sample: Dictionary) -> bool:
	return _links(sample, true) and _contact(sample).get("hit") == sample.members[1].facts.best_guard


func _bounds() -> bool:
	for field in ["tick","end","self","other","excess","sum","absent","foreign","repeat","unknown","null","legacy","canonical","count"]:
		var sample := _sample()
		var facts: Dictionary = sample.members[1].facts
		var hit: Dictionary = facts.best_guard
		match field:
			"tick": hit.tick = 16
			"end": hit.tick = sample.ticks
			"self": hit.victim_id = "2"
			"other": hit.victim_id = "3"
			"excess": hit.blocked = 34
			"sum":
				hit.blocked = 4294967295
				sample.members[0].blocked = hit.blocked
			"absent": facts.belt[1] = 0
			"foreign": facts.secondary = "cover"
			"repeat": facts.belt[3] = 4
			"unknown": facts.belt[3] = 11
			"null": facts.belt = null
			"legacy":
				facts.erase("belt")
				facts.secondary = "cover"
			"canonical":
				facts.belt = [1,4,9,0,0]
				facts.secondary = "cover"
				facts.sunder_equipped = false
			"count": sample.members[1].useful.cover = 0
		if _links(sample) or not _contact(sample).is_empty():
			return false
	return true


func _assistance() -> bool:
	var sample := _sample()
	var names := {"1":"A","2":"B"}
	var victim: Dictionary = sample.members[0]
	var author: Dictionary = sample.members[1]
	author.useful.cover = 0
	victim.facts = {"best_heal":{"tick":26,"action_id":4,"primary":{"hero_id":"2","restored":1}}}
	if Assistance._choose(sample.members, sample.ticks, names).get("kind") != "cover":
		return false
	author.facts.belt[1] = 0
	if not Assistance._choose(sample.members, sample.ticks, names).is_empty():
		return false
	victim.facts.best_heal.tick = 76
	return Assistance._choose(sample.members, sample.ticks, names).get("kind") == "heal"


func _brace() -> bool:
	var sample := _sample()
	var author: Dictionary = sample.members[1]
	author.facts.belt[1] = 3
	author.facts.best_guard.by_attack = "brace_hit"
	author.useful = {"brace_hit":1}
	sample.members[0].brace_blocked = 2
	if not _earlier(sample):
		return false
	sample.members[0].brace_blocked = 1
	return not _links(sample)


func _initialize() -> void:
	var sample := _sample()
	if not _links(sample) or not _earlier(sample):
		quit(1)
		return
	sample.members[1].facts.best_guard.tick = 163
	if not _links(sample) or not _bounds() or not _assistance() or not _brace():
		quit(1)
		return
	print("GL_DECISION_BELT_OK")
	quit(0)
