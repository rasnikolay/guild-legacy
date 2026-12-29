extends RefCounted

# A rigid piece is baked once. Its local Y runs between the two joints.
const SATIN := preload("res://volume/satin.tres")
const MATTE := preload("res://volume/matte.tres")

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()


static func axes(direction: Vector3, front: Vector3 = Vector3.BACK) -> Basis:
	var y := direction.normalized()
	if y.is_zero_approx():
		return Basis.IDENTITY
	var x := y.cross(front)
	if x.length_squared() < 0.0001:
		x = y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.UP)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


static func span(link: Node3D, start: Vector3, end: Vector3, front: Vector3 = Vector3.BACK) -> void:
	var axis := end - start
	var frame := axes(axis, front)
	frame.y *= maxf(axis.length(), 0.0001)
	link.transform = Transform3D(frame, start)


static func bend(start: Vector3, end: Vector3, pole: Vector3, upper: float, lower: float) -> Vector3:
	var axis := end - start
	if axis.is_zero_approx():
		return start + pole.normalized() * upper
	var distance := axis.length()
	var along := (distance * distance + upper * upper - lower * lower) / (2.0 * distance)
	var lift := sqrt(maxf(0.0, upper * upper - along * along))
	return start + axis.normalized() * along + pole.slide(axis.normalized()).normalized() * lift


static func turn(root: Node3D, facing: Vector2) -> void:
	var direction := Vector2.RIGHT if facing.is_zero_approx() else facing
	root.rotation.y = atan2(direction.x, direction.y)


func tri(a: Vector3, b: Vector3, c: Vector3, pigment: Color) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 1e-16:
		return
	normal = normal.normalized()
	# Godot's front faces use clockwise winding.
	for point: Vector3 in [a, c, b]:
		_points.append(point)
		_normals.append(normal)
		_colors.append(pigment)


func fade_triangle(a: Vector3, b: Vector3) -> void:
	tri(Vector3.ZERO, a, b, Color.WHITE)
	_colors[-1] = Color(1, 1, 1, 0)
	_colors[-2] = Color(1, 1, 1, 0)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, pigment: Color) -> void:
	tri(a, b, c, pigment)
	tri(a, c, d, pigment)


# Sections from bottom to top: (half width, height, half depth, forward drift).
func loft(rows: Array, palette: Array, count: int = 10, origin: Vector3 = Vector3.ZERO) -> void:
	var last := PackedVector3Array()
	for layer: int in rows.size():
		var row: Vector4 = rows[layer]
		var center := origin + Vector3(0, row.y, row.w)
		var ring := PackedVector3Array()
		for i: int in count:
			var angle := TAU * i / count
			ring.append(center + Vector3(row.x * sin(angle), 0, row.z * cos(angle)))
		var tint: Color = palette[maxi(0, layer - 1) % palette.size()]
		for i: int in count:
			var j := (i + 1) % count
			if layer == 0:
				tri(center, ring[j], ring[i], tint.darkened(0.22))
			else:
				var dry := 0.025 * ((i * 3 + layer * 7) % 5)
				quad(last[i], last[j], ring[j], ring[i], tint.darkened(dry))
			if layer == rows.size() - 1:
				tri(center, ring[i], ring[j], tint)
		last = ring


func bulb(center: Vector3, radius: Vector3, pigment: Color, sides: int = 8) -> void:
	var rows := []
	for h: float in [-0.95, -0.55, 0.1, 0.70, 0.98]:
		var ratio := sqrt(1.0 - h * h)
		rows.append(Vector4(radius.x * ratio, radius.y * h, radius.z * ratio, 0))
	loft(rows, [pigment.darkened(0.25), pigment.darkened(0.1), pigment, pigment.lightened(0.06)], sides, center)


func rod(start: Vector3, end: Vector3, r0: float, r1: float, tint: Color, count: int = 6) -> void:
	var frame := axes(end - start)
	for i: int in count:
		var a := TAU * i / count
		var b := TAU * (i + 1) / count
		var u := frame.x * sin(a) + frame.z * cos(a)
		var v := frame.x * sin(b) + frame.z * cos(b)
		quad(start + u * r0, start + v * r0, end + v * r1, end + u * r1, tint)
		tri(start, start + v * r0, start + u * r0, tint)
		tri(end, end + u * r1, end + v * r1, tint)


func attach(parent: Node3D, label: String, surface: Material = SATIN) -> MeshInstance3D:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _points
	data[Mesh.ARRAY_NORMAL] = _normals
	data[Mesh.ARRAY_COLOR] = _colors
	var shape := ArrayMesh.new()
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	shape.surface_set_material(0, surface)
	var piece := MeshInstance3D.new()
	piece.name = label
	piece.mesh = shape
	parent.add_child(piece, true)
	return piece
