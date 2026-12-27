extends RefCounted

# A contact owns its trace. Keep only positions and IDs, never references
# to actors from a room that may be replaced before the next draw.
const Company := preload("res://r02/insignia/company.gd")
const JADE := Color("#75eed6")
const GOLD := Color("#ffcf82")
const COPPER := Color("#ff9754")
const INK := Color("#102431")
var _source := -1
var _action := -1
var _ids: Array[int] = []
var _charges: Dictionary[int, int] = {}
var _extra := 0
var _striker := -1
var _hand := Vector2.INF
var _from: Vector2
var _to: Dictionary[int, Vector2] = {}
var _emblem := -1
var _cover := 0
var _formation := false
var _bonus := 0


func _init(event: Dictionary) -> void:
	match event.attack:
		"cover":
			_source = int(event.actor_id)
			_action = int(event.action_id)
			var recipients: Array = event.get("cover_ids", [])
			var charges: Array = event.get("cover_charges", [])
			for i in recipients.size():
				var id := int(recipients[i])
				if id in _ids:
					continue
				_ids.append(id)
				# Index before filtering. The order need not match the formation.
				if charges.size() == recipients.size() and int(charges[i]) in [1, 2]:
					_charges[id] = int(charges[i])
		"counter":
			_cover = int(event.get("cover_blocked", 0))
			_formation = int(event.get("formation_blocked", 0)) > 0
			_source = int(event.get("cover_actor_id", -1))
			_action = int(event.get("cover_action_id", -1))
		"sunder":
			_bonus = int(event.get("shield_bonus", 0))
			_extra = clampi(int(event.get("finish_damage", 0)), 0, 2)
			_striker = int(event.actor_id)


func capture(mark: Vector2, members: Dictionary) -> void:
	if _extra > 0 and members.has(_striker):
		# Keep the bonus marks on the acting side of the stroke. When three
		# allies strike one target, the target silhouette stays unobscured.
		_hand = members[_striker].position + Vector2(49, -19) - mark
	if _action < 0 or not members.has(_source):
		return
	_emblem = members[_source].emblem
	_from = members[_source].position + Vector2(-14, -33) - mark
	_to.clear()
	for id in _ids:
		if not members.has(id):
			continue
		var recipient = members[id]
		# A later cast can have replaced this one in the same packet.
		# Keep its weapon contact, but do not add a second shield.
		if recipient.ward_action >= 0 and (recipient.ward_action != _action
				or recipient.ward_owner != _source):
			continue
		_to[id] = recipient.position + Vector2(-25, -20) - mark


func paint(canvas: Node2D, axis: Vector2, life: float) -> void:
	var fade := 1.0 - smoothstep(0.35, 1.0, life)
	for id: int in _to:
		_transfer(canvas, id, life, fade)
	if _cover > 0 and _emblem >= 0:
		# The original provider is carried by this hit even on the last charge.
		var at := -axis * (27 + 8 * life)
		var side := axis.orthogonal()
		for i in mini(_cover, 2):
			var point := at - axis * (6 * i)
			var line := PackedVector2Array([point - side * 11, point - axis * 5, point + side * 11])
			canvas.draw_polyline(line, Color(INK, fade), 5, true)
			canvas.draw_polyline(line, Color(JADE, fade), 2.5, true)
		if life < 0.6:
			Company.stamp(canvas, at - axis * 18, _emblem, 7.0)
	if _formation:
		var center := (-axis).angle()
		for sign_y: float in [-1.0, 1.0]:
			var a := center + sign_y * 0.67
			canvas.draw_arc(Vector2.ZERO, 15 + life * 10, a - 0.25, a + 0.25,
					7, Color(JADE, fade), 4, true)
	if _bonus > 0:
		_split(canvas, axis, life, fade)
	if _extra > 0 and _hand != Vector2.INF:
		_notches(canvas, life, fade)


func _notches(canvas: Node2D, life: float, fade: float) -> void:
	for i in _extra:
		var at := _hand + Vector2(8 * i, -7 * life)
		var a := at + Vector2(-4, 7)
		var b := at + Vector2(4, -7)
		canvas.draw_line(a, b, Color(INK, fade), 6, true)
		canvas.draw_line(a, b, Color(COPPER, fade), 3.3, true)
		canvas.draw_line(at, b, Color(Color.WHITE, fade), 1.8, true)


func _transfer(canvas: Node2D, id: int, life: float, fade: float) -> void:
	var end := _to[id]
	if id != _source:
		var bend := _from.lerp(end, 0.5) + Vector2(-41, -21)
		var path := PackedVector2Array()
		for i in 13:
			var t := i / 12.0
			path.append(_from.lerp(bend, t).lerp(bend.lerp(end, t), t))
		canvas.draw_polyline(path, Color(INK, fade * 0.74), 4, true)
		canvas.draw_polyline(path, Color(JADE, fade * 0.86), 1.8, true)
		var u := minf(1, life * 1.8)
		var bead := _from.lerp(bend, u).lerp(bend.lerp(end, u), u)
		canvas.draw_circle(bead, 4, Color(Company.TONES[_emblem], fade), true, -1, true)
	var size := 1.0 + 0.26 * sin(PI * life)
	canvas.draw_set_transform(end, 0, Vector2.ONE * size)
	var guard := PackedVector2Array([Vector2(0, -11), Vector2(10, -7), Vector2(8, 4),
			Vector2(0, 12), Vector2(-8, 4), Vector2(-10, -7), Vector2(0, -11)])
	canvas.draw_colored_polygon(guard.slice(0, 6), Color(INK, fade))
	canvas.draw_polyline(guard, Color(JADE, fade), 2.2, true)
	if life < 0.6:
		Company.stamp(canvas, Vector2.ZERO, _emblem, 6.5)
	if _charges.has(id):
		var count := _charges[id]
		for i in count:
			var at := Vector2((i - 0.5 * (count - 1)) * 7, 11)
			canvas.draw_circle(at, 3.5, Color(INK, fade))
			canvas.draw_circle(at, 2.4, Color(GOLD, fade))
	canvas.draw_set_transform(Vector2.ZERO)


func _split(canvas: Node2D, axis: Vector2, life: float, fade: float) -> void:
	var side := axis.orthogonal()
	var width := 1.9 + minf(10, _bonus) * 0.22
	var split := PackedVector2Array([-side * 19, -axis * 6 - side * 2,
			axis * 5 + side * 2, side * 20])
	canvas.draw_polyline(split, Color(INK, fade), width + 3, true)
	canvas.draw_polyline(split, Color(COPPER, fade), width, true)
	for direction: float in [-1.0, 1.0]:
		var shard := side * direction * (12 + life * 25) - axis * 14 * life
		canvas.draw_colored_polygon(PackedVector2Array([shard - axis * 6,
				shard + side * direction * 9, shard + axis * 3]), Color(0.81, 0.96, 1.0, fade))
