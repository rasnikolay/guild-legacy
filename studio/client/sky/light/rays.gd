extends Node2D


func set_environment(seconds: float, daylight: float, rain: float, wind: float) -> void:
	var light := $Light as Polygon2D
	var sun := smoothstep(0.06, 0.96, daylight) * (1.0 - smoothstep(0.02, 0.82, rain))
	light.visible = sun > 0.0
	if not light.visible:
		return

	var surface := light.material as ShaderMaterial
	var breeze := lerpf(0.32, 1.0, clampf(wind, 0.0, 1.0))
	# Разные ветви закрывают просвет независимо. Ветер меняет размах, сохраняя фазу.
	var sway := Vector4(
		sin(seconds * 0.37) + 0.24 * sin(seconds * 0.91),
		sin(seconds * 0.51 + 1.8),
		sin(seconds * 0.29 + 4.1) + 0.21 * cos(seconds * 0.76),
		cos(seconds * 0.62 + 0.5)
	) * breeze
	# За один оборот смещение равно периоду сетки в шейдере.
	var flow := Vector4(
		fposmod(seconds * 0.076, 64.0),
		fposmod(seconds * -0.035, 64.0),
		cos(seconds * 0.56) * breeze,
		sin(seconds * 0.56) * breeze
	)
	surface.set_shader_parameter(&"sun", sun)
	surface.set_shader_parameter(&"sway", sway)
	surface.set_shader_parameter(&"flow", flow)
