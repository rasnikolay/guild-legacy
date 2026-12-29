extends RefCounted

# Номер участка = (глава − 1) × 4 + номер десятка с нуля.
# pixels — исходный размер PNG. knots — путь от старта к рубежу в пикселях
# от левого верхнего угла. stops — индексы десяти знаков среди узлов.
# edges[0] и edges[1] задают пары знаков слева направо и сверху вниз
# в порядке вычисления зазоров. Порядок прохождения от них не зависит.
const MAPS := {
	# I
	0: {
		"path":"res://studio/chapters/ford.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(88,457),Vector2(146,448),Vector2(190,432),Vector2(247,392),Vector2(292,364),
			Vector2(349,349),Vector2(411,355),Vector2(462,378),Vector2(496,415),Vector2(549,470),
			Vector2(609,504),Vector2(660,523),Vector2(692,527),Vector2(730,521),Vector2(794,503),
			Vector2(838,502),Vector2(885,509),Vector2(923,516),Vector2(961,511),Vector2(1009,486),
			Vector2(1070,465),Vector2(1120,468),Vector2(1178,490),Vector2(1230,507),Vector2(1294,515),
			Vector2(1335,510),Vector2(1368,499),Vector2(1406,470),Vector2(1419,441),Vector2(1414,412),
			Vector2(1433,383),Vector2(1493,356)
		],
		"stops":[0,3,6,9,12,17,20,23,26,31],
		"edges":[
			[[0,1],[1,2],[3,4],[4,5],[5,6],[6,7],[7,8]],
			[[2,3],[9,8],[1,3]]
		]
	},
	1: {
		"path":"res://studio/chapters/scenery/mill.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(90,394),Vector2(146,417),Vector2(188,450),Vector2(243,493),Vector2(295,521),
			Vector2(355,536),Vector2(402,533),Vector2(452,517),Vector2(500,484),Vector2(549,439),
			Vector2(610,409),Vector2(669,391),Vector2(708,384),Vector2(758,383),Vector2(810,388),
			Vector2(881,406),Vector2(957,433),Vector2(1045,466),Vector2(1118,486),Vector2(1214,502),
			Vector2(1275,503),Vector2(1330,497),Vector2(1381,485),Vector2(1443,454),Vector2(1480,415),
			Vector2(1515,383),Vector2(1549,363)
		],
		"stops":[0,3,6,9,12,15,17,19,22,26],
		"edges":[
			[[1,2],[3,4],[4,5],[5,6],[6,7],[7,8]],
			[[9,8],[0,1],[3,2]]
		]
	},
	2: {
		"path":"res://studio/chapters/scenery/heather.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(78,551),Vector2(134,529),Vector2(188,490),Vector2(225,467),Vector2(282,446),
			Vector2(329,438),Vector2(374,442),Vector2(445,461),Vector2(521,499),Vector2(588,532),
			Vector2(666,549),Vector2(720,551),Vector2(770,545),Vector2(812,534),Vector2(875,503),
			Vector2(929,468),Vector2(971,445),Vector2(1026,433),Vector2(1083,436),Vector2(1129,449),
			Vector2(1181,470),Vector2(1260,491),Vector2(1312,491),Vector2(1355,480),Vector2(1387,461)
		],
		"stops":[0,3,6,8,10,13,16,19,21,24],
		"edges":[
			[[1,2],[3,4],[4,5],[6,7],[7,8],[8,9]],
			[[2,3],[6,5],[1,0]]
		]
	},
	3: {
		"path":"res://studio/chapters/scenery/gate.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(89,464),Vector2(152,454),Vector2(204,430),Vector2(247,404),Vector2(292,385),
			Vector2(342,378),Vector2(400,390),Vector2(449,417),Vector2(491,454),Vector2(541,503),
			Vector2(590,529),Vector2(650,546),Vector2(692,545),Vector2(762,531),Vector2(850,510),
			Vector2(915,495),Vector2(1012,482),Vector2(1088,481),Vector2(1180,484),Vector2(1262,483),
			Vector2(1338,458),Vector2(1376,416),Vector2(1416,388),Vector2(1509,351)
		],
		"stops":[0,3,6,9,12,14,16,18,20,23],
		"edges":[
			[[1,2],[2,3],[4,5],[5,6],[6,7],[7,8]],
			[[9,8],[1,0],[3,4]]
		]
	},
	# II
	4: {
		"path":"res://studio/chapters/scenery/strand.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(151,410),Vector2(212,423),Vector2(266,444),Vector2(308,484),Vector2(343,517),
			Vector2(397,540),Vector2(451,551),Vector2(524,555),Vector2(596,542),Vector2(645,519),
			Vector2(684,481),Vector2(739,433),Vector2(797,408),Vector2(886,395),Vector2(947,400),
			Vector2(1000,419),Vector2(1049,447),Vector2(1104,481),Vector2(1192,516),Vector2(1257,530),
			Vector2(1349,534),Vector2(1424,524),Vector2(1503,498)
		],
		"stops":[0,3,6,8,11,13,16,18,20,22],
		"edges":[
			[[1,2],[2,3],[4,5],[5,6],[7,8],[8,9]],
			[[0,1],[4,3],[6,7]]
		]
	},
	5: preload("chapter_ii.gd").SECTION_20,
	6: preload("chapter_ii.gd").SECTION_30,
	7: preload("chapter_ii.gd").SECTION_40,
	# III
	8: {
		"path":"res://studio/chapters/scenery/cliff.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(96,588),Vector2(183,577),Vector2(238,561),Vector2(265,541),Vector2(276,516),
			Vector2(303,520),Vector2(352,546),Vector2(408,566),Vector2(475,583),Vector2(556,599),
			Vector2(642,611),Vector2(732,619),Vector2(820,622),Vector2(891,619),Vector2(974,611),
			Vector2(1055,587),Vector2(1132,545),Vector2(1190,526),Vector2(1260,518),Vector2(1352,505),
			Vector2(1402,485),Vector2(1427,451),Vector2(1447,422),Vector2(1478,405),Vector2(1540,390)
		],
		"stops":[0,2,7,9,11,13,15,17,19,24],
		"edges":[
			[[0,1],[1,2],[3,4],[4,5],[5,6],[7,8],[8,9]],
			[[7,6],[2,3]]
		]
	},
	9: {
		"path":"res://studio/chapters/scenery/span.png",
		"pixels":Vector2(1671,941),
		"knots":[
			Vector2(192,727),Vector2(246,726),Vector2(301,718),Vector2(389,691),Vector2(475,661),
			Vector2(542,634),Vector2(596,595),Vector2(599,565),Vector2(567,532),Vector2(568,515),
			Vector2(616,498),Vector2(669,487),Vector2(734,474),Vector2(819,456),Vector2(906,431),
			Vector2(991,402),Vector2(1077,380),Vector2(1159,366),Vector2(1235,359),Vector2(1327,355),
			Vector2(1434,334),Vector2(1545,306),Vector2(1555,290),Vector2(1518,277),Vector2(1424,263),
			Vector2(1322,247)
		],
		"stops":[0,3,6,11,13,15,17,19,21,25],
		"edges":[
			[[3,4],[4,5],[5,6],[6,7],[7,8]],
			[[9,7],[9,6],[3,2]]
		]
	},
	10: {
		"path":"res://studio/chapters/scenery/smelter.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(1340,779),Vector2(1246,788),Vector2(1160,761),Vector2(1090,737),Vector2(989,707),
			Vector2(899,695),Vector2(807,684),Vector2(712,676),Vector2(622,667),Vector2(532,655),
			Vector2(420,632),Vector2(332,605),Vector2(237,559),Vector2(180,518),Vector2(151,489),
			Vector2(172,465),Vector2(195,438),Vector2(191,414),Vector2(155,398),Vector2(99,367),
			Vector2(89,347),Vector2(111,328),Vector2(166,307),Vector2(200,290)
		],
		"stops":[0,2,4,6,8,10,12,15,19,23],
		"edges":[
			[[7,6],[5,4],[4,3],[3,2],[2,1],[1,0]],
			[[9,8],[8,7],[6,5]]
		]
	},
	11: {
		"path":"res://studio/chapters/scenery/crater.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(208,713),Vector2(221,731),Vector2(266,749),Vector2(381,769),Vector2(455,777),
			Vector2(573,779),Vector2(668,772),Vector2(760,756),Vector2(906,722),Vector2(970,702),
			Vector2(955,670),Vector2(1044,647),Vector2(1195,625),Vector2(1323,601),Vector2(1382,579),
			Vector2(1396,562),Vector2(1346,540),Vector2(1216,515),Vector2(1124,489),Vector2(1160,474),
			Vector2(1287,448),Vector2(1444,425),Vector2(1549,398),Vector2(1570,376),Vector2(1539,360),
			Vector2(1392,331)
		],
		"stops":[0,3,5,7,10,12,15,18,22,25],
		"edges":[
			[[0,1],[1,2],[2,3],[3,4],[9,8]],
			[[7,5]]
		]
	},
	# IV
	12: {
		"path":"res://studio/chapters/scenery/garden.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(89,404),Vector2(119,435),Vector2(156,483),Vector2(223,531),Vector2(274,552),
			Vector2(334,564),Vector2(392,562),Vector2(447,549),Vector2(523,516),Vector2(580,506),
			Vector2(628,511),Vector2(674,519),Vector2(741,497),Vector2(823,486),Vector2(892,490),
			Vector2(977,509),Vector2(1064,527),Vector2(1146,533),Vector2(1242,518),Vector2(1322,488),
			Vector2(1356,456),Vector2(1338,406),Vector2(1370,380),Vector2(1443,361),Vector2(1508,343)
		],
		"stops":[0,3,6,8,11,13,15,17,19,24],
		"edges":[
			[[1,2],[2,3],[3,4],[5,6],[6,7],[7,8]],
			[[9,8],[0,1],[5,4]]
		]
	},
	13: preload("chapter_iv.gd").SECTION_20,
	14: preload("chapter_iv.gd").SECTION_30,
	15: preload("chapter_iv.gd").SECTION_40,
	# V
	16: {
		"path":"res://studio/chapters/scenery/rift.png",
		"pixels":Vector2(1672,941),
		"knots":[
			Vector2(105,488),Vector2(160,475),Vector2(208,445),Vector2(261,392),Vector2(307,365),
			Vector2(363,355),Vector2(420,364),Vector2(461,385),Vector2(503,435),Vector2(558,487),
			Vector2(620,514),Vector2(716,535),Vector2(788,539),Vector2(863,532),Vector2(945,506),
			Vector2(985,498),Vector2(1041,498),Vector2(1106,508),Vector2(1190,506),Vector2(1280,484),
			Vector2(1364,450),Vector2(1388,421),Vector2(1411,385),Vector2(1492,343)
		],
		"stops":[0,3,6,9,11,13,16,18,20,23],
		"edges":[
			[[1,2],[3,4],[4,5],[5,6],[6,7],[7,8]],
			[[9,8],[2,3],[1,0]]
		]
	},
	17: preload("chapter_v.gd").SECTION_20,
	18: preload("chapter_v.gd").SECTION_30,
	19: preload("chapter_v.gd").SECTION_40,
}
