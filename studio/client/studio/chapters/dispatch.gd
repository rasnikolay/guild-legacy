extends RefCounted

## Приказы с карты и из обучения открывают один строй. Передача приказа
## происходит только с кнопки самого строя, независимо от способа входа.
const UI := preload("skin.gd")
const Portraits := preload("res://actors/portraits/portraits.gd")

var stage := 0
var farming := false
var focus := ""
var _drafts := {}
var _roster := []
var _clock := -1

func reset() -> void:
	stage=0
	_drafts.clear()
	_roster.clear()
	_clock=-1

static func _can_keep(members: Array, slots: Array, first: bool, founder: int) -> bool:
	if first and founder not in slots: return false
	for id in slots:
		if id!=0 and not members.any(func(h): return int(h.id)==id): return false
	return true

func open(page: Control, n: int, farm: bool, source: String) -> void:
	if page._pending or page._watching or page.world.visible or page.lineup.visible or not page._known(n): return
	if page.view.copy or (farm and n>page.cleared): return
	if page.modal.visible: page.modal.close()
	if page._chapter_for(n) != page.chapter:
		page._world_open(n)
		return
	if page.selected!=n: page._pick(n)
	stage=n
	farming=farm
	focus=source
	var limit:=int(page.view.limits[page._chapter_for(n)-1])
	var first: bool=n>page.cleared
	var founder:=int(page.home.founder_id)
	_roster=page.view.heroes.duplicate(true)
	var slots: Array=[0,0,0,0,0]
	var line: Array=page._line_for(n)
	for i in line.size():
		slots[[0,2,3,1,4][i]]=int(line[i])
	# Закрепляем последний подтверждённый строй в этой главе отдельно от
	# назначений на фарм. После явной смены отряда берём его новый состав.
	var saved: Dictionary=_drafts.get(page.chapter,{})
	if not farm and saved.get("line",[])==line and _can_keep(_roster,saved.slots,first,founder):
		slots=saved.slots.duplicate()
	if not first and (farm or _busy(slots)):
		var free: Array=_roster.filter(func(hero): return hero.busy.is_empty())
		if not free.is_empty():
			slots=[int(free[0].id),0,0,0,0]
	page.card.dismiss()
	page.board.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_DISABLED
	page.board.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_DISABLED
	page.lineup.open({"stage":n,"title":"%s · Уровень %d"%[page.view.places[(n-1)/10],int(page.view.entries[n-1].local)],"limit":limit,"first":first,
			"farm":farm,"founder":founder,"slots":slots,"heroes":_roster})

func _busy(slots: Array) -> bool:
	return _roster.any(func(hero): return int(hero.id) in slots and not hero.busy.is_empty())

func close(page: Control) -> void:
	page.lineup.dismiss()
	page.board.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_INHERITED
	page.board.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_INHERITED
	if stage>0 and page.board.is_visible_in_tree():
		var button: Button=page.labels.get_node_or_null(NodePath(focus))
		if not button: button=page.labels.get_node_or_null("Action")
		if button and not button.disabled: button.grab_focus()
	stage=0
	_roster=[]

func submit(slots: Array, confirmed: bool, page: Control) -> void:
	var n:=stage
	close(page)
	if n<=0 or n!=page.selected or page._pending: return
	page._order({"kind":"farm" if farming else "deploy","stage":n,
			"slots":slots,"confirmed":confirmed},"Farming" if farming else "")

func remember(page: Control) -> void:
	var result: Dictionary=page.receipt
	if not result.get("slots") is Array: return
	var n:=int(result.last.stage)
	var slots: Array=result.slots.map(func(id):return int(id))
	_drafts[page._chapter_for(n)]={"slots":slots,"line":page._line_for(n)}

# Изменение задания требует нового согласия, обычная выплата его не сбрасывает.
func stale(people: Array) -> bool:
	if people.size()!=_roster.size(): return true
	for i in people.size():
		var old: Dictionary=_roster[i]
		var current: Dictionary=people[i]
		if old.id!=current.id or old.busy!=current.busy or old.warning!=current.warning: return true
	return false

func _paid_recall(home: Dictionary, now: int) -> bool:
	return home.get("farm_hold",false) and home.get("farm_hold_reason","")=="space" \
		and home.get("farms",[]).size()==1 and int(home.get("farm_recall_before_ms",0))>now


func hold_note(home: Dictionary) -> String:
	if home.get("farm_hold_reason","") == "item_ids":
		return "Не хватает свободных номеров вещей. Срок сохранён."
	if _paid_recall(home,floori(Time.get_unix_time_from_system()*1000.0)):
		return "При отзыве проверим, поместится ли весь расчёт."
	if home.get("forge")==false:
		return "Сроки сохранены. Доступен экспорт кампании."
	return "Освободите место в сумке, чтобы продолжить фарм."


func show_groups(page: Control, focus_name: String = "") -> void:
	var groups: Array=page.home.get("farms",[])
	if page._pending or page._watching or groups.is_empty(): return
	var button: Button=page.labels.get_node_or_null("Farms")
	if not button: return
	page._panel="Farms"
	page.modal.open_panel("Отряды на фарме",button,page.board,116+130*mini(3,groups.size()))
	var panel: Control=page.modal.sheet
	var held: bool=page.home.get("farm_hold",false)
	var note:=hold_note(page.home) if held else "Каждый отряд проводит один бой в минуту до отзыва."
	UI.text(panel,Rect2(32,66,560,26),note,16,UI.WARN if held else UI.MUTED)
	var scroller:=ScrollContainer.new()
	panel.add_child(scroller)
	scroller.name="List"
	scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroller.follow_focus=true
	scroller.position=Vector2(24,98)
	scroller.size=Vector2(576,130*mini(3,groups.size()))
	var content:=Control.new()
	scroller.add_child(content)
	content.name="Rows"
	content.custom_minimum_size=Vector2(548,130*groups.size())
	var stops: Array[Button]=[]
	for i in groups.size():
		var f: Dictionary=groups[i]
		var y:=130*i
		var token:=str(int(f.hero))
		var portrait:=TextureRect.new()
		content.add_child(portrait)
		portrait.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		portrait.texture=Portraits.get_portrait(int(f.hero))
		portrait.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.mouse_filter=Control.MOUSE_FILTER_IGNORE
		portrait.position=Vector2(4,y+4)
		portrait.size=Vector2(76,80)
		UI.text(content,Rect2(94,y,304,30),"%s   ·   %s"%[f.label,f.team],19,UI.TITLE,false,true)
		UI.text(content,Rect2(94,y+33,312,23),"Побед %d из %d"%[f.wins,f.attempts],16,UI.MUTED)
		var total := "+%d зол.   ·   +%d опыта каждому   ·   Вещей %d"%[f.gold,f.xp,f.items]
		UI.text(content,Rect2(14,y+85,536,30),total,16,UI.GOOD)
		UI.text(content,Rect2(94,y+58,308,22),"",16,UI.GOLD).name="Timer"+token
		var stop:=UI.button(content,"Stop"+token,Rect2(406,y+18,138,48),"Отозвать",
				page._order.bind({"kind":"stop_farm","hero":int(f.hero)},"RecallFarm"))
		stop.accessibility_name="Отозвать отряд с этапа %s. %s"%[f.label,f.team]
		stops.append(stop)
	page.modal.seal()
	page.modal.focusables.append_array(stops)
	preload("res://studio/navigation.gd").link([page.modal.focusables])
	_clock=-1
	tick(page)
	for b: Button in stops:
		if b.name==focus_name and not b.disabled: b.grab_focus()

func tick(page: Control) -> void:
	if page._panel!="Farms" or not page.modal.visible: return
	var now:=floori(Time.get_unix_time_from_system()*1000.0)
	if _clock>now and _clock<=now+1000: return
	_clock=now+1000
	for f: Dictionary in page.home.get("farms",[]):
		var timer: Label=page.modal.sheet.get_node_or_null("List/Rows/Timer"+str(int(f.hero)))
		if not timer: continue
		var stop: Button=page.modal.sheet.get_node("List/Rows/Stop"+str(int(f.hero)))
		var ms:=int(f.next_at_ms)-now
		# Только сеанс может предложить расчёт всех сроков вместе с отзывом.
		var recover:=ms<=0 and _paid_recall(page.home,now)
		if ms<=0 and not recover and stop.has_focus(): page.modal.x_button.grab_focus()
		UI.path_access(stop,ms>0 or recover)
		if page.home.get("farm_hold",false):
			timer.text="Пауза · Нет номеров" if page.home.get("farm_hold_reason","")=="item_ids" else "Пауза · Не хватает места"
		elif ms<=0:
			timer.text="Расчёт за %d мин"%(1+(-ms)/60000)
		else:
			var left:=ceili(ms/1000.0)
			_clock=mini(_clock,now+ms-(left-1)*1000)
			timer.text="До боя  %d:%02d"%[left/60,left%60]
