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
var _recipient := -1
var _receipt := Vector2.INF
var _saved := 0
var _waiting := false
var _passed := false
var _striker := -1
var _strike_mark := Vector2.INF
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
			_formation = event.get("formation_blocked") == 1
			_source = int(event.get("cover_actor_id", -1))
			_action = int(event.get("cover_action_id", -1))
			if _cover > 0:
				_saved = clampi(int(event.get("rally_ticks", 0)), 0, 30)
				_waiting = event.get("rally_pending", false) == true
				if _saved > 0 or _waiting:
					_recipient = int(event.victim_id)
		"sunder":
			_bonus = int(event.get("shield_bonus", 0))
			_extra = clampi(int(event.get("finish_damage", 0)), 0, 2)
			_striker = int(event.actor_id)
			if event.has("relay_actor_id"):
				_recipient = int(event.relay_actor_id)
				_source = _striker
				_action = int(event.action_id)
				_passed = true
		"basic":
			_action = int(event.get("relay_action_id", -1))
			if _action >= 0:
				_striker = int(event.actor_id)
				_extra = clampi(int(event.get("relay_damage", 0)), 0, 3)
				_passed = true


func capture(mark: Vector2, members: Dictionary) -> void:
	if _extra > 0 and members.has(_striker):
		# Keep the bonus marks on the acting side of the stroke. When three
		# allies strike one target, the target silhouette stays unobscured.
		_strike_mark = members[_striker].position + Vector2(24, 14) - mark
	if _action < 0 or (_cover > 0 and _action == 0) or not members.has(_source):
		return
	_emblem = members[_source].emblem
	if members.has(_recipient):
		var offset := Vector2(-59, -43 if _passed else -12)
		_receipt = members[_recipient].position + offset - mark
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


func brace_provider(members: Dictionary, response: float) -> void:
	# Impacts removes unverified cover_blocked before this contact is built.
	if _cover > 0 and _action > 0 and response > 0.0 and members.has(_source):
		members[_source].brace_response(response)


func paint(canvas: Node2D, axis: Vector2, life: float, response: float) -> void:
	var fade := 1.0 - smoothstep(0.35, 1.0, life)
	for id: int in _to:
		_seal(canvas, id, life, fade)
	var weight := fade if response < 0.0 else response
	if _cover > 0 and _emblem >= 0 and weight > 0.0:
		# The original provider is carried by this hit even on the last charge.
		var at := -axis * (23 + 5 * (1.0 - weight))
		canvas.draw_set_transform(at)
		var shield := PackedVector2Array([Vector2(0,-12), Vector2(10,-8), Vector2(8,4),
				Vector2(0,12), Vector2(-8,4), Vector2(-10,-8), Vector2(0,-12)])
		canvas.draw_colored_polygon(shield.slice(0,6), Color(INK, weight))
		canvas.draw_polyline(shield, Color(JADE, weight), 2.2, true)
		if weight > 0.4:
			Company.stamp(canvas, Vector2.ZERO, _emblem, 7.0)
		canvas.draw_set_transform(Vector2.ZERO)
		var side := axis.orthogonal()
		for i in mini(_cover, 2):
			var point := at - axis * (14 + 6 * i)
			var line := PackedVector2Array([point - side * 8, point - axis * 4, point + side * 8])
			canvas.draw_polyline(line, Color(INK, weight), 5, true)
			canvas.draw_polyline(line, Color(JADE, weight), 2.5, true)
	# Как и поглощение прикрытием, дуга следует за откликом на теле.
	# При ×4 возраст следа клинка успевает достичь END раньше отклика.
	if _formation and weight > 0.0:
		var center := (-axis).angle()
		for sign_y: float in [-1.0, 1.0]:
			var a := center + sign_y * 0.67
			canvas.draw_arc(Vector2.ZERO, 15 + life * 10, a - 0.25, a + 0.25,
					7, Color(JADE, weight), 4, true)
	if _bonus > 0:
		_wedge(canvas, axis, fade)
	if _receipt != Vector2.INF:
		_receipt_mark(canvas, life, fade)
	if _extra > 0 and _strike_mark != Vector2.INF:
		_notches(canvas, life, fade)


func _receipt_mark(canvas: Node2D, life: float, fade: float) -> void:
	# Two independent lanes. Show the provider on the receiving side
	# instead of drawing another trail through the entire party.
	if life < 0.64:
		Company.stamp(canvas, _receipt + Vector2(17, 0 if _passed else 8), _emblem, 6.0)
	canvas.draw_circle(_receipt, 12, Color(INK, fade), true, -1, true)
	if _passed:
		for i in 2:
			_chevron(canvas, _receipt + Vector2(7 * i - 5 + 3 * life, 0), fade)
	elif _waiting:
		var top := _receipt - Vector2(0, 6)
		var bottom := _receipt + Vector2(0, 6)
		for point: Vector2 in [top, bottom]:
			canvas.draw_colored_polygon(PackedVector2Array([point - Vector2(6, 0),
					point + Vector2(6, 0), _receipt]), Color(GOLD, fade))
	elif _saved > 0:
		var start := -PI * 0.5
		var finish := start + TAU * _saved / 30.0
		canvas.draw_arc(_receipt, 8, start, finish, 24, Color(JADE, fade), 3, true)
		canvas.draw_line(_receipt, _receipt + Vector2.from_angle(finish) * 8, Color(GOLD, fade), 3, true)


func _chevron(canvas: Node2D, at: Vector2, fade: float) -> void:
	var shape := PackedVector2Array([at - Vector2(3, 5), at + Vector2(2, 0), at + Vector2(-3, 5)])
	canvas.draw_polyline(shape, Color(INK, fade), 5, true)
	canvas.draw_polyline(shape, Color(GOLD, fade), 2.8, true)


func _notches(canvas: Node2D, life: float, fade: float) -> void:
	for i in _extra:
		var at := _strike_mark + Vector2(8 * i, -7 * life)
		if _passed:
			_chevron(canvas, at, fade)
			continue
		var a := at + Vector2(-4, 7)
		var b := at + Vector2(4, -7)
		canvas.draw_line(a, b, Color(INK, fade), 6, true)
		canvas.draw_line(a, b, Color(COPPER, fade), 3.3, true)
		canvas.draw_line(at, b, Color(Color.WHITE, fade), 1.8, true)


func links_below(canvas: Node2D, life: float) -> void:
	var fade := 1.0 - smoothstep(0.35, 1.0, life)
	for id: int in _to:
		if id == _source:
			continue
		var end := _to[id]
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


func _seal(canvas: Node2D, id: int, life: float, fade: float) -> void:
	var end := _to[id]
	var size := 1.0 + 0.26 * sin(PI * life)
	canvas.draw_set_transform(end, 0, Vector2.ONE * size)
	# A round seal acknowledges delivery. Only the incoming blow earns a shield.
	canvas.draw_circle(Vector2.ZERO, 9.5, Color(INK, fade), true, -1, true)
	canvas.draw_arc(Vector2.ZERO, 9, 0, TAU, 22, Color(JADE, fade), 1.8, true)
	if life < 0.6:
		Company.stamp(canvas, Vector2.ZERO, _emblem, 6.5)
	if _charges.has(id):
		var count := _charges[id]
		for i in count:
			var at := Vector2((i - 0.5 * (count - 1)) * 7, 11)
			canvas.draw_circle(at, 3.5, Color(INK, fade))
			canvas.draw_circle(at, 2.4, Color(GOLD, fade))
	canvas.draw_set_transform(Vector2.ZERO)


func _wedge(canvas: Node2D, axis: Vector2, fade: float) -> void:
	# Extra pressure can leave the shield intact.
	var side := axis.orthogonal() * 4.0
	var tip := -axis * 8.0
	var heel := -axis * 16.0
	var wedge := PackedVector2Array([heel + side, tip, heel - side])
	canvas.draw_polyline(wedge, Color(INK, fade), 5, true)
	canvas.draw_polyline(wedge, Color(COPPER, fade), 2.5, true)
