extends RefCounted

## Разрезы в пикселях yard.png. Вершины соседних планов общие.
## Горы и селения сдвигаются целиком. Стыки проходят по дымке и зелени.
const HILLS := 0.48
const FALLS := 0.36
const HEIGHT := 940.0
const WIDTH := 1672.0

# X, низ гор, начало и конец дальних селений, неподвижный город.
# За правой кромкой леса остаётся крыша, её не сдвигаем.
const SKY := [
	[0, 30, 58, 286, 336],
	[76, 49, 85, 286, 336],
	[178, 40, 85, 286, 336],
	[231, 162, 206, 286, 326],
	[296, 177, 205, 286, 326],
	[383, 182, 210, 282, 307],
	[423, 166, 194, 248, 284],
	[480, 165, 192, 230, 265],
	[552, 164, 193, 230, 256],
	[605, 188, 219, 229, 259],
	[676, 157, 189, 215, 241],
	[738, 132, 166, 213, 246],
	[789, 137, 170, 197, 217],
	[855, 133, 163, 187, 213],
	[927, 108, 144, 154, 189],
	[964, 73, 104, 112, 145],
	[991, 44, 71, 79, 108],
	[1120, 50, 73, 80, 104],
	[1160, 33, 54, 60, 82],
	[1240, 32, 54, 60, 82],
	[1340, 32, 54, 60, 82],
	[1672, 32, 54, 60, 82],
]

# X, конец неподвижного плана, просвет в ущелье, ближний берег.
# На крутом участке у моста последнее число задаёт собственный X берега.
const BANKS := [
	[0, 455, 462, 470, 492],
	[96, 455, 462, 470, 493],
	[143, 450, 455, 460, 479],
	[182, 450, 455, 460, 479],
	[230, 489, 494, 499, 524],
	[281, 486, 490, 494, 517],
	[345, 491, 495, 499, 519],
	[376, 524, 529, 534, 548, 364],
	[401, 554, 559, 564, 574, 384],
	[421, 598, 603, 608, 622, 390],
	[449, 618, 629, 636, 665, 415],
	[472, 619, 642, 653, 693],
	[521, 617, 641, 694, 730],
	[562, 577, 615, 697, 731],
	[596, 581, 612, 729, 777],
	[632, 634, 676, 774, 815],
	[674, 685, 732, 800, 839],
	[709, 732, 782, 812, 848],
	[762, 786, 829, 841, 880],
	[811, 836, 879, 888, 925],
	[877, 836, 879, 888, 925],
	[1370, 837, 844, 851, 884],
	[1430, 876, 880, 884, 911],
	[1496, 869, 875, 880, 906],
	[1560, 868, 873, 878, 902],
	[1603, 806, 816, 823, 860],
	[1636, 706, 721, 731, 770],
	[1672, 610, 630, 640, 681],
]

var _points := PackedVector2Array()
var _weights := PackedVector2Array()
var _indices := PackedInt32Array()


func build() -> ArrayMesh:
	for cut in SKY:
		var x := float(cut[0])
		var far := Vector2(minf(x / 76.0, 1.0), 1.0) * clampf((1340.0 - x) / 100.0, 0.0, 1.0)
		_column(x, [0, 24, cut[1], cut[2], cut[3], cut[4], 440],
				[Vector2(far.x, 0), far, far, far * HILLS, far * HILLS, Vector2.ZERO, Vector2.ZERO])
	for cut in BANKS:
		var x := float(cut[0])
		var bank := float(cut[5]) if cut.size() > 5 else x
		var water := Vector2.ONE * FALLS if x >= 472 and x <= 811 else Vector2.ZERO
		_column(x, [440, cut[1], cut[2], cut[3], cut[4], HEIGHT],
				[Vector2.ZERO, Vector2.ZERO, water, water, _bank(bank, cut[4]), _bank(bank, HEIGHT)], bank)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_TEX_UV] = _weights
	arrays[Mesh.ARRAY_INDEX] = _indices
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return surface


# Углы картины неподвижны. На каждом ближнем берегу смещение линейно
# от угла, поэтому карнизы, перила и кладка остаются прямыми.
static func _bank(x: float, y: float) -> Vector2:
	if x <= 762:
		return -Vector2(x / 762.0, (HEIGHT - y) / 470.0)
	if x >= 1430:
		return -Vector2((WIDTH - x) / 250.0, (HEIGHT - y) / 340.0)
	return Vector2.ZERO


func _column(x: float, heights: Array, weights: Array, bank := -1.0) -> void:
	var stride := heights.size()
	for i in stride:
		var index := _points.size()
		var at := bank if bank >= 0.0 and i >= stride - 2 else x
		_points.append(Vector2(at, heights[i]))
		_weights.append(weights[i])
		if x > 0 and i > 0:
			var left := index - stride
			_indices.append_array(PackedInt32Array([left - 1, index - 1, left, left, index - 1, index]))
