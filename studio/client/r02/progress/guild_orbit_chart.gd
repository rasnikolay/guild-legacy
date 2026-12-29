extends RefCounted

# Координаты храним относительно Сердца. Увеличение и сдвиг меняют только проекцию.
const OVERVIEW := 0
const TALENTS := 1
const RANKS := 2
const GROUPS := ["Основатель", "Спутники", "Все герои", "Добыча"]

class Point:
	var id: int
	var at: Vector2
	var title: String
	var group: int
	var tier: int
	var rank: int
	var limit: int
	var cost: int
	var icon: String
	var effect: String
	var neighbors: Array[int] = []
	var available := false
	var step := -1

	func _init(row: Dictionary, index: int, center: Vector2) -> void:
		id = index
		at = Vector2(float(row.x), float(row.y)) - center
		title = str(row.name)
		group = int(row.group)
		tier = int(row.tier)
		rank = int(row.rank)
		limit = int(row.max)
		cost = int(row.cost)
		icon = str(row.icon)
		effect = str(row.effect)

	func owned() -> bool:
		return id == 0 or rank > 0

	func visible_at(detail: int, chosen: int) -> bool:
		if id == chosen:
			return true
		if tier < 0:
			return detail == RANKS
		return tier != 1 or detail > OVERVIEW or rank > 0 or step >= 0

	func radius(detail: int) -> float:
		match tier:
			0: return 35.0 if detail == OVERVIEW else 27.0
			3: return 25.0 if detail == OVERVIEW else 18.0
			2: return 18.0 if detail == OVERVIEW else 11.0
			1: return 11.0
			_: return 6.4

	func heading() -> String:
		if group < 0:
			return "Сердце гильдии"
		var kind: String = GROUPS[group]
		if tier < 0:
			return "%s  ·  Ранг %d / %d" % [kind, rank, limit]
		if tier == 3:
			return kind + "  ·  Ключевой талант"
		return kind


class Link:
	var a: Point
	var b: Point
	var bridge: bool

	func _init(start: Point, end: Point, cross: bool) -> void:
		a = start
		b = end
		bridge = cross
		a.neighbors.append(b.id)
		b.neighbors.append(a.id)

	func planned() -> bool:
		return a.step >= 0 and b.step >= 0 and absi(a.step - b.step) == 1

	func terminal() -> bool:
		return (a.tier < 0 and a.neighbors.size() == 1) or (b.tier < 0 and b.neighbors.size() == 1)


var nodes: Array[Point] = []
var links: Array[Link] = []
var route: Array[int] = []
var chosen := 0
var sector := -1
var points := 0
var locked := ""


func read(data: Dictionary) -> void:
	links.clear()
	nodes.clear()
	points = int(data.get("points", 0))
	locked = str(data.get("locked", ""))
	var rows: Array = data.get("nodes", [])
	if rows.is_empty():
		mark(0, [])
		return
	var origin := Vector2(float(rows[0].x), float(rows[0].y))
	for i in rows.size():
		nodes.append(Point.new(rows[i], i, origin))
	for edge: Array in data.get("edges", []):
		var a := int(edge[0])
		var b := int(edge[1])
		if valid(a) and valid(b):
			links.append(Link.new(nodes[a], nodes[b], bool(edge[2])))
			if nodes[a].owned():
				nodes[b].available = true
			if nodes[b].owned():
				nodes[a].available = true
	mark(chosen, route)


func valid(id: int) -> bool:
	return id >= 0 and id < nodes.size()


# Кратчайшая цепочка изученных узлов нужна только для пробега света.
# Цену и состав покупки по-прежнему определяет маршрут от последнего изученного.
func from_heart(id: int) -> Array[int]:
	var result: Array[int] = []
	if not valid(id) or not nodes[id].owned():
		return result
	var pending: Array[int] = [id]
	var toward := {id: -1}
	var cursor := 0
	while cursor < pending.size() and not toward.has(0):
		var current := pending[cursor]
		cursor += 1
		for next in nodes[current].neighbors:
			if not toward.has(next) and nodes[next].owned():
				toward[next] = current
				pending.append(next)
	var step := 0
	while toward.has(step):
		result.append(step)
		step = toward[step]
	return result


func mark(id: int, path: Array) -> void:
	chosen = id if valid(id) else 0
	for point in nodes:
		point.step = -1
	route = []
	for value in path:
		var index := int(value)
		if not valid(index):
			continue
		nodes[index].step = route.size()
		route.append(index)


func in_sector(point: Point) -> bool:
	return sector < 0 or point.group < 0 or point.group == sector or point.step >= 0 or point.id == chosen


func state(point: Point) -> String:
	if point.id == 0:
		return "Общая прибавка гильдии"
	if point.rank >= point.limit:
		return "Предельный ранг" if point.tier < 0 else "Изучено"
	if not locked.is_empty():
		return locked
	var status := "Нужен путь"
	if point.owned() or point.available:
		status = "Доступно" if points >= point.cost else "Не хватает очков"
	var unit := "за ранг" if point.tier < 0 else "за талант"
	var noun := "очко" if point.cost == 1 else ("очка" if point.cost < 5 else "очков")
	return "%s  ·  %d %s %s" % [status, point.cost, noun, unit]


# Направление задаёт игрок. Из видимых узлов выбираем ближайший с учётом отклонения от оси.
func nearest(axis: Vector2, detail: int) -> int:
	if not valid(chosen):
		return -1
	var best := INF
	var result := -1
	for point in nodes:
		if point.id == chosen or not point.visible_at(detail, chosen):
			continue
		var offset := point.at - nodes[chosen].at
		var ahead := offset.dot(axis)
		if ahead <= 0.1:
			continue
		var transverse := absf(offset.cross(axis))
		var weight := offset.length() + 1.65 * transverse + transverse * transverse / ahead
		if weight < best:
			best = weight
			result = point.id
	return result
