extends RefCounted

# Карта выдаёт самый дешёвый путь от любого изученного узла. Другие пути
# строим, по очереди пропуская одно ребро первого пути. Изученное не покупаем.
var _nodes: Array
var _links: Array = []


func setup(data: Dictionary) -> void:
	_nodes = data.nodes
	_links.clear()
	for i in _nodes.size():
		_links.append([])
	for pair: Array in data.edges:
		var a := int(pair[0])
		var b := int(pair[1])
		_links[a].append(b)
		_links[b].append(a)


func choices(id: int) -> Array:
	var row: Dictionary = _nodes[id]
	if id == 0 or int(row.rank) >= int(row.max):
		return []
	if int(row.rank) > 0:
		return [{"source":id, "path":[id], "price":int(row.cost)}]
	var first := _find(id)
	if first.is_empty():
		return []
	var result := [first]
	if first.path.size() == 1:
		return result
	var previous := int(first.source)
	var seen := {str(first.path):true}
	for hop in first.path:
		var option := _find(id, previous, int(hop))
		previous = int(hop)
		if option.is_empty() or seen.has(str(option.path)):
			continue
		seen[str(option.path)] = true
		result.append(option)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.price == b.price:
			if a.path.size() == b.path.size():
				return str(a.path) < str(b.path)
			return a.path.size() < b.path.size()
		return a.price < b.price)
	return result.slice(0, 3)


func _find(target: int, skip_a := -1, skip_b := -1) -> Dictionary:
	# Обратный поиск Дейкстры. Ближайший по цене изученный узел
	# завершает поиск. Цена узла учитывается при выходе из него.
	var costs := PackedInt32Array()
	costs.resize(_nodes.size())
	costs.fill(2147483647)
	costs[target] = 0
	var next := PackedInt32Array()
	next.resize(_nodes.size())
	next.fill(-1)
	var buckets := [[target]]
	var price := 0
	while price < buckets.size():
		if buckets[price].is_empty():
			price += 1
			continue
		var at := int(buckets[price].pop_back())
		if costs[at] != price:
			continue
		if int(_nodes[at].rank) > 0:
			var path := []
			var step := next[at]
			while step >= 0:
				path.append(step)
				step = next[step]
			return {"source":at, "path":path, "price":price}
		var offered := price + int(_nodes[at].cost)
		while buckets.size() <= offered:
			buckets.append([])
		for to: int in _links[at]:
			if costs[to] <= offered or (at == skip_a and to == skip_b) or (at == skip_b and to == skip_a):
				continue
			costs[to] = offered
			next[to] = at
			buckets[offered].append(to)
	return {}
