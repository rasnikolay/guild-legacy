extends Node2D


func set_temperature(color: Color) -> void:
	for layer: Sprite2D in [$Distance, $Structure, $Fabric]:
		layer.material.set_shader_parameter(&"temperature", Vector3(color.r, color.g, color.b))


func set_environment(seconds: float, daylight: float, rain: float, wind: float) -> void:
	var state := Vector4(seconds, clampf(daylight, 0.0, 1.0),
			clampf(rain, 0.0, 1.0), clampf(wind, 0.0, 1.0))
	for layer: Sprite2D in [$Distance, $Structure, $Fabric]:
		var surface := layer.material as ShaderMaterial
		surface.set_shader_parameter(&"conditions", state)
