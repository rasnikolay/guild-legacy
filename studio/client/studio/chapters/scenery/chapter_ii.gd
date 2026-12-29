extends RefCounted

# Оригинальные панорамы для Guild Legacy, ImageGen по strand.png и предыдущим
# видам этой бухты. Разметка вручную в пикселях исходников по scenery/README.md.

const SECTION_20 := {
	"path":"res://studio/chapters/scenery/pier.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(251,716),Vector2(273,731),Vector2(301,739),Vector2(354,732),Vector2(400,721),
		Vector2(506,694),Vector2(556,682),Vector2(665,652),Vector2(727,639),Vector2(829,615),
		Vector2(906,605),Vector2(961,575),Vector2(1018,546),Vector2(1085,529),Vector2(1165,503),
		Vector2(1233,480),Vector2(1311,460),Vector2(1342,433),Vector2(1377,413),Vector2(1411,399),
		Vector2(1496,384),Vector2(1531,375),Vector2(1544,367),Vector2(1554,339)
	],
	"stops":[0,4,6,8,10,12,14,16,19,23],
	"edges":[
		[[0,1],[1,2],[2,3],[3,4],[5,6],[6,7],[8,9]],
		[[8,7],[5,4]]
	]
}

const SECTION_30 := {
	"path":"res://studio/chapters/scenery/cove.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(116,389),Vector2(171,418),Vector2(216,463),Vector2(210,483),Vector2(169,520),
		Vector2(154,556),Vector2(192,596),Vector2(269,648),Vector2(363,686),Vector2(455,714),
		Vector2(564,742),Vector2(675,761),Vector2(776,778),Vector2(886,788),Vector2(990,792),
		Vector2(1110,789),Vector2(1206,778),Vector2(1323,748),Vector2(1425,708),Vector2(1503,668),
		Vector2(1530,617),Vector2(1561,566),Vector2(1581,520),Vector2(1565,477),Vector2(1505,430),
		Vector2(1470,393),Vector2(1485,371),Vector2(1540,346)
	],
	"stops":[0,5,8,10,12,14,16,18,22,27],
	"edges":[
		[],
		[]
	]
}

const SECTION_40 := {
	"path":"res://studio/chapters/scenery/beacon.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(1547,681),Vector2(1517,698),Vector2(1452,707),Vector2(1361,713),Vector2(1265,710),
		Vector2(1173,706),Vector2(1080,702),Vector2(983,695),Vector2(886,686),Vector2(795,676),
		Vector2(702,665),Vector2(605,652),Vector2(513,636),Vector2(420,615),Vector2(329,585),
		Vector2(247,553),Vector2(204,526),Vector2(173,480),Vector2(185,450),Vector2(220,425),
		Vector2(257,408),Vector2(305,394)
	],
	"stops":[0,3,5,7,9,11,13,15,18,21],
	"edges":[
		[[8,9],[7,6],[6,5],[5,4],[4,3],[3,2],[2,1],[1,0]],
		[[8,7]]
	]
}
