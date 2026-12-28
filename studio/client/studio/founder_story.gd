extends RefCounted

# Только текущая сессия создания. Существующая кампания показывает состояние двора.
const Role := preload("res://r02/insignia/role.gd")
const INTRO := "— Эй, с клинком! Суп стынет!\n— А имя?"
const TRAINING := "— Имя вырежи на стойке. Кем иду, напишу мелом."
const PAID := "— Держи мел. Кем идёшь?"
const TRIAL := {"sweep":"— Двое сразу? Как раз по руке.", "brace_hit":"— Ударю и встречу ответ."}
var _id := ""
var _review := {}
var _paid := false
var _return_role := ""


func _person(home: Dictionary) -> Dictionary:
	if _id.is_empty() or home.get("founder_id") != _id or home.get("hero_id") != _id:
		return {}
	var chapter: Variant = home.get("briefing")
	if not chapter is Dictionary or chapter.get("founder_id") != _id or not chapter.get("role") is Dictionary:
		return {}
	for hero in home.get("heroes",[]):
		if hero.get("id") == _id and hero.get("role") is Dictionary and hero.role == chapter.role and hero.get("name") == home.get("founder"):
			return hero
	return {}


static func _ending(home: Dictionary, person: Dictionary) -> String:
	var name: String = person.name
	var unique: bool = home.heroes.filter(func(row): return row.name.nocasecmp_to(name) == 0).size() == 1
	if name.is_empty() or name.length() > 14 or not unique or Role.ROLES.values().any(func(title): return title.nocasecmp_to(name) == 0):
		return "От ворот зовут по имени. «Вот теперь иду!»"
	return "— %s, суп стынет!\n— Вот теперь иду!" % name


func submitted(request: Dictionary, page: String) -> void:
	if request.op != "confirm" or page != "progress" or request.get("key") != _review.get("key"):
		_review = {}


func receive(op: String, answer: Dictionary) -> void:
	var review := _review
	_review = {}
	if op in ["create","open","init","confirm_copy","saves"]:
		_id = ""
		_paid = false
		_return_role = ""
	if not answer.get("ok",false) or answer.get("page") == "blocked":
		_return_role = ""
		return
	var home: Dictionary = answer.home if answer.get("home") is Dictionary else {}
	var destination: String = answer.get("page","")
	if op == "create" and destination == "home":
		_id = home.get("founder_id","")
	if _id.is_empty():
		return
	var person := _person(home)
	if not _return_role.is_empty():
		if destination == "home" and op == "home":
			if not person.is_empty() and person.role.get("id") == _return_role and home.get("yard",{}).get("training") == true:
				answer.yard_line = _ending(home,person)
			_id = ""
			_return_role = ""
		elif destination != "progress" or op != "progress":
			_id = ""
			_return_role = ""
		return
	if person.is_empty():
		return
	if op == "confirm" and TRIAL.has(review.get("id")):
		var result: Dictionary = answer.view if answer.get("view") is Dictionary else {}
		if (destination == "progress" and result.get("hero_id") == _id and result.get("skills",{}).get("secondary") == review.id
				and home.get("yard",{}).get("training") == true and person.role.get("id") == Role.SECONDARY[review.id]
				and [home.gold,home.metal] == review.have):
			_return_role = person.role.id
		return
	if person.role.get("id") != "swordsman":
		return
	if op == "create":
		answer.yard_line = INTRO
		return
	if destination != "progress" or not answer.get("view") is Dictionary:
		return
	var view: Dictionary = answer.view
	if view.get("hero_id") != _id or not view.get("skills") is Dictionary:
		return
	var skills: Dictionary = view.skills
	var training: bool = home.get("yard",{}).get("training") == true
	if not training and skills.get("training") == false and home.get("wins") == "1":
		for row in skills.actions:
			if row.id == "training" and row.available and not row.selected and not row.key.is_empty():
				row.founder_line = TRAINING
	if op == "skill_preview" and view.get("skill_offer") is Dictionary:
		var offer: Dictionary = view.skill_offer
		for row in skills.actions:
			if not row.available or row.selected or row.key.is_empty() or offer.get("key","").is_empty():
				continue
			if [row.title,row.gold,row.metal,row.effect] != [offer.title,offer.gold,offer.metal,offer.effect]:
				continue
			if row.id == "training" and row.has("founder_line"):
				_review = {"id":row.id,"key":offer.key}
			elif _paid and training and TRIAL.has(row.id) and row.gold == 0 and row.metal == 0 and row.get("role_after") is Dictionary and row.role_after.id == Role.SECONDARY[row.id]:
				_review = {"id":row.id,"key":offer.key,"have":[home.gold,home.metal]}
				row.founder_line = TRIAL[row.id]
			return
	if op != "confirm" or not training or not skills.training or review.is_empty():
		return
	var follow: Variant = view.get("follow_up")
	if not follow is Dictionary or follow.get("hero_id") != _id:
		return
	if review.id == "training" and follow.get("research_id") == "training":
		_paid = true
		view.founder_line = PAID
