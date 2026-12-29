extends RefCounted

# Контракт карты. Координаты в поле 840 × 480, от левого верхнего угла.
# Участок 0 — I–10. Десять центров кнопок идут в порядке прохождения.
# Для нарисованной карты можно передать больше узлов и десять их индексов:
# промежуточные узлы меняют изгибы, но не номера и не число остановок.
const STOPS := [
	# I
	[Vector2(63,348),Vector2(107,261),Vector2(176,181),Vector2(282,206),Vector2(333,288),
		Vector2(470,319),Vector2(579,352),Vector2(683,343),Vector2(712,264),Vector2(778,180)],
	[Vector2(62,264),Vector2(120,343),Vector2(228,323),Vector2(279,244),Vector2(382,200),
		Vector2(513,232),Vector2(560,311),Vector2(663,353),Vector2(719,274),Vector2(777,190)],
	[Vector2(61,200),Vector2(117,279),Vector2(181,358),Vector2(284,339),Vector2(339,260),
		Vector2(441,224),Vector2(547,236),Vector2(614,315),Vector2(719,325),Vector2(777,241)],
	[Vector2(64,273),Vector2(166,344),Vector2(269,347),Vector2(325,268),Vector2(383,189),
		Vector2(488,200),Vector2(567,279),Vector2(627,358),Vector2(731,296),Vector2(776,209)],
	# II
	[Vector2(64,320),Vector2(167,352),Vector2(230,273),Vector2(283,194),Vector2(387,200),
		Vector2(444,279),Vector2(503,358),Vector2(612,338),Vector2(696,272),Vector2(776,188)],
	[Vector2(62,202),Vector2(105,281),Vector2(208,327),Vector2(311,315),Vector2(358,236),
		Vector2(461,195),Vector2(563,237),Vector2(596,317),Vector2(700,343),Vector2(779,252)],
	[Vector2(64,263),Vector2(165,211),Vector2(267,228),Vector2(310,307),Vector2(413,350),
		Vector2(517,319),Vector2(558,231),Vector2(665,188),Vector2(731,267),Vector2(780,351)],
	[Vector2(62,357),Vector2(113,278),Vector2(184,199),Vector2(290,190),Vector2(350,269),
		Vector2(405,348),Vector2(510,349),Vector2(614,305),Vector2(674,226),Vector2(777,206)],
	# III
	[Vector2(62,247),Vector2(169,196),Vector2(212,275),Vector2(264,354),Vector2(370,332),
		Vector2(438,252),Vector2(544,209),Vector2(647,237),Vector2(712,326),Vector2(777,235)],
	[Vector2(64,228),Vector2(120,310),Vector2(224,349),Vector2(269,265),Vector2(342,185),
		Vector2(491,251),Vector2(565,333),Vector2(669,351),Vector2(714,268),Vector2(778,183)],
	[Vector2(64,201),Vector2(166,222),Vector2(220,301),Vector2(325,351),Vector2(430,334),
		Vector2(548,305),Vector2(584,226),Vector2(687,192),Vector2(737,271),Vector2(778,355)],
	[Vector2(63,303),Vector2(167,345),Vector2(227,266),Vector2(342,238),Vector2(384,317),
		Vector2(487,344),Vector2(602,305),Vector2(633,226),Vector2(735,191),Vector2(779,275)],
	# IV
	[Vector2(62,275),Vector2(119,354),Vector2(222,348),Vector2(286,269),Vector2(348,190),
		Vector2(450,208),Vector2(554,243),Vector2(610,322),Vector2(716,329),Vector2(778,245)],
	[Vector2(64,346),Vector2(166,326),Vector2(223,247),Vector2(324,199),Vector2(427,233),
		Vector2(485,312),Vector2(587,356),Vector2(650,277),Vector2(706,198),Vector2(780,282)],
	[Vector2(64,195),Vector2(106,274),Vector2(206,344),Vector2(311,328),Vector2(362,249),
		Vector2(465,196),Vector2(568,216),Vector2(620,295),Vector2(723,321),Vector2(779,237)],
	[Vector2(63,320),Vector2(165,358),Vector2(230,279),Vector2(291,200),Vector2(393,221),
		Vector2(447,300),Vector2(551,345),Vector2(654,343),Vector2(708,264),Vector2(778,180)],
	# V
	[Vector2(63,200),Vector2(112,279),Vector2(179,358),Vector2(281,335),Vector2(334,256),
		Vector2(471,214),Vector2(573,242),Vector2(617,321),Vector2(720,339),Vector2(778,255)],
	[Vector2(64,224),Vector2(167,205),Vector2(219,284),Vector2(324,343),Vector2(431,346),
		Vector2(498,267),Vector2(544,188),Vector2(646,206),Vector2(692,285),Vector2(777,351)],
	[Vector2(64,340),Vector2(112,261),Vector2(218,209),Vector2(322,210),Vector2(353,289),
		Vector2(462,338),Vector2(567,317),Vector2(630,238),Vector2(733,219),Vector2(778,306)],
	[Vector2(63,354),Vector2(116,275),Vector2(172,196),Vector2(275,187),Vector2(342,266),
		Vector2(399,345),Vector2(502,353),Vector2(609,331),Vector2(673,252),Vector2(778,215)],
]

var curve: Curve2D
var stops := PackedVector2Array()
var distances := PackedFloat32Array()


func _init(knots: PackedVector2Array, indices := PackedInt32Array()) -> void:
	curve=smooth(knots)
	if indices.is_empty():
		stops=knots
	else:
		for i in indices: stops.append(knots[i])
	for point in stops:
		distances.append(curve.get_closest_offset(point))


# Направление касательной общее для двух соседних дуг. Длина ручки
# ограничена коротким плечом, чтобы изгиб не проскочил мимо поворота.
static func smooth(knots: PackedVector2Array) -> Curve2D:
	var line := Curve2D.new()
	line.bake_interval=2.0
	for i in knots.size():
		var a := knots[i]-knots[maxi(i-1,0)]
		var b := knots[mini(i+1,knots.size()-1)]-knots[i]
		var direction := (a.normalized()+b.normalized()).normalized()
		var arm := direction*minf(a.length(),b.length())*0.36
		line.add_point(knots[i],-arm,arm)
	return line


# Расстояние от начала в единицах рисунка. Номер отрезка начинается с нуля.
func middle(segment: int) -> float:
	return (distances[segment]+distances[segment+1])*0.5


func normal(at: float) -> Vector2:
	var a := curve.sample_baked(maxf(at-3.0,0.0))
	var b := curve.sample_baked(minf(at+3.0,curve.get_baked_length()))
	return (b-a).normalized().orthogonal()
