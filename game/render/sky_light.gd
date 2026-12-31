class_name SkyLight
extends Node3D
## Sky, sun, moon, haze, wind and the wet or white look of the ground, all from one WeatherState.

## Which photographed sky suits the hour and the clouds: picture, sun height in it, and the light it gives.
## fill is extra light from all around for the darker skies, so the ball and the ground stay easy to see on a TV.
## lit and shade colour the sunny and the shadowed side of the drifting clouds.
## The light's height follows the picture, so shadows always agree with the sky on screen.
const LOOKS := {
	clear = { height = 43.0, sun = Color(1.0, 0.95, 0.86), energy = 3.3, sky = 1.0, fill = 0.0, haze = Color(0.62, 0.74, 0.88), lit = 1.9, shade = Color(0.42, 0.50, 0.63) },
	partly = { height = 48.0, sun = Color(1.0, 0.95, 0.87), energy = 3.1, sky = 1.15, fill = 0.0, haze = Color(0.66, 0.75, 0.87), lit = 1.9, shade = Color(0.44, 0.50, 0.60) },
	overcast = { height = 50.0, sun = Color(0.92, 0.95, 1.0), energy = 1.5, sky = 1.3, fill = 0.9, haze = Color(0.68, 0.72, 0.76), lit = 0.75, shade = Color(0.34, 0.37, 0.40) },
	storm = { height = 50.0, sun = Color(0.85, 0.9, 1.0), energy = 1.0, sky = 1.1, fill = 0.8, haze = Color(0.5, 0.54, 0.58), lit = 0.45, shade = Color(0.20, 0.22, 0.25) },
	low_clear = { height = 19.0, sun = Color(1.0, 0.83, 0.62), energy = 3.0, sky = 0.95, fill = 0.25, haze = Color(0.75, 0.76, 0.78), lit = 1.6, shade = Color(0.40, 0.43, 0.52) },
	low_partly = { height = 17.0, sun = Color(1.0, 0.82, 0.62), energy = 2.8, sky = 1.0, fill = 0.25, haze = Color(0.74, 0.74, 0.77), lit = 1.6, shade = Color(0.40, 0.42, 0.50) },
	sunset = { height = 9.0, sun = Color(1.0, 0.62, 0.36), energy = 2.5, sky = 0.7, fill = 1.3, haze = Color(0.85, 0.66, 0.52), lit = 1.3, shade = Color(0.30, 0.26, 0.32) },
	sunset_cloudy = { height = 9.0, sun = Color(1.0, 0.60, 0.36), energy = 2.1, sky = 0.75, fill = 1.3, haze = Color(0.76, 0.63, 0.55), lit = 1.1, shade = Color(0.28, 0.24, 0.29) },
	dusk = { height = 14.0, sun = Color(1.0, 0.80, 0.66), energy = 2.3, sky = 0.85, fill = 1.9, haze = Color(0.62, 0.55, 0.64), lit = 0.9, shade = Color(0.36, 0.28, 0.38) },
	night = { height = 32.0, sun = Color(0.62, 0.76, 1.0), energy = 2.4, sky = 0.35, fill = 0.75, haze = Color(0.10, 0.15, 0.24), lit = 0.35, shade = Color(0.07, 0.12, 0.20) },
}

var sun := DirectionalLight3D.new()
var to_sun := Vector3.UP
var _look := Vector4(0.0, 0.0, 0.0, 85.0)
var _env := Environment.new()
var _sky := ShaderMaterial.new()
var _rays := MeshInstance3D.new()


func _init() -> void:
	_sky.shader = preload("res://render/shaders/sky.gdshader")
	_env.background_mode = Environment.BG_SKY
	_env.sky = Sky.new()
	_env.sky.sky_material = _sky
	_env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	_env.sky.process_mode = Sky.PROCESS_MODE_QUALITY
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = 1.18
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.13
	_env.adjustment_saturation = 1.12
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_sky_affect = 0.0
	_env.fog_sun_scatter = 0.12
	var world := WorldEnvironment.new()
	world.environment = _env
	add_child(world)
	_rays.mesh = QuadMesh.new()
	_rays.material_override = ShaderMaterial.new()
	_rays.material_override.shader = preload("res://render/shaders/sunrays.gdshader")
	_rays.material_override.render_priority = -90             # after the clouds, before everything else
	_rays.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000))
	_rays.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rays)
	sun.shadow_enabled = true
	# Two layers: every layer draws all the trees again, and four cost more than the rest of the picture.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 85.0
	sun.directional_shadow_split_1 = 0.1            # the sharp layer covers the golfer and little more
	sun.directional_shadow_fade_start = 0.75
	sun.shadow_normal_bias = 1.2
	sun.shadow_bias = 0.1
	sun.shadow_blur = 1.0
	add_child(sun)
	# Overlapping leaves are drawn many times over here, so this size decides what shadows cost: 4096 looks the
	# same and costs four times as much. Godot rounds anything in between up to 4096.
	RenderingServer.directional_shadow_atlas_set_size(2048, true)


## For a machine that draws on the processor.
func hide_rays() -> void:
	_rays.mesh = null


## Past this many metres the ground shader uses the precomputed tree shade.
func set_shadow_reach(metres: float) -> void:
	sun.directional_shadow_max_distance = metres
	_look.w = metres
	RenderingServer.global_shader_parameter_set(&"course_look", _look)


static func look_for(w: WeatherState) -> StringName:
	if w.sun_elevation_deg < -7.0:
		return &"night"
	if w.sun_elevation_deg < -1.0:
		return &"dusk"
	if w.thunder or w.rain_mm_h > 2.5:
		return &"storm"
	if w.cloud > 0.8 or w.rain_mm_h > 0.1 or w.fog > 0.5:
		return &"overcast"
	if w.sun_elevation_deg < 8.0:
		return &"sunset" if w.cloud < 0.35 else &"sunset_cloudy"
	if w.sun_elevation_deg < 27.0:
		return &"low_clear" if w.cloud < 0.25 else &"low_partly"
	return &"clear" if w.cloud < 0.2 else &"partly"


func apply(w: WeatherState) -> void:
	var id := look_for(w)
	var look: Dictionary = LOOKS[id]
	# At night the light is the moon: put it where it lights the course from the side.
	var azimuth := w.sun_azimuth_deg if id != &"night" else w.sun_azimuth_deg + 180.0
	var height: float = look.height
	to_sun = (Heading.to_dir(azimuth) * cos(deg_to_rad(height)) + Vector3.UP * sin(deg_to_rad(height))).normalized()
	sun.look_at_from_position(Vector3.ZERO, -to_sun, Vector3.UP if height < 80.0 else Vector3.FORWARD)
	sun.light_color = look.sun
	sun.light_energy = look.energy * (1.0 - 0.6 * w.fog)
	var haze: Color = look.haze
	_sky.set_shader_parameter(&"picture", load("res://assets/nature/sky/%s.jpg" % id))
	_sky.set_shader_parameter(&"sun_azimuth", deg_to_rad(azimuth))
	_sky.set_shader_parameter(&"brightness", look.sky)
	_sky.set_shader_parameter(&"haze", haze)
	_sky.set_shader_parameter(&"fogginess", clampf(w.fog, 0.0, 1.0))
	_sky.set_shader_parameter(&"sun_dir", to_sun)
	var disc: float = 0.0 if id in [&"overcast", &"storm", &"dusk"] else 1.0
	_sky.set_shader_parameter(&"sun_disc", Vector3(look.sun.r, look.sun.g, look.sun.b) * disc * (0.12 if id == &"night" else 1.0))
	_env.ambient_light_sky_contribution = 0.6 if look.fill > 0.0 else 1.0
	# Bluish, as from the open sky. A pink haze would turn green grass brown.
	_env.ambient_light_color = Color(0.86, 0.93, 1.0)
	_env.ambient_light_energy = look.fill / 0.4
	_env.fog_light_color = haze
	_env.fog_light_energy = 0.9
	var wet := clampf(w.rain_mm_h / 2.0, 0.0, 1.0) * float(not w.snow)
	_env.fog_density = 0.00035 + 0.0003 * clampf(w.humidity / 100.0, 0.0, 1.0) + 0.012 * w.fog * w.fog + 0.0012 * clampf(w.rain_mm_h / 6.0, 0.0, 1.0)
	_env.fog_aerial_perspective = 0.25
	var dir := w.wind_vector().normalized() if w.wind_ms > 0.05 else Vector3.RIGHT
	# Shadows of clouds that pass over the course; under a closed lid there are none.
	var clouds: float = { clear = 0.3, partly = 0.62, low_clear = 0.25, low_partly = 0.5, sunset_cloudy = 0.3 }.get(id, 0.0)
	var rays: ShaderMaterial = _rays.material_override
	rays.set_shader_parameter(&"to_sun", to_sun)
	rays.set_shader_parameter(&"tint", Vector3(look.sun.r, look.sun.g, look.sun.b))
	rays.set_shader_parameter(&"strength", { partly = 0.5, low_clear = 0.35, low_partly = 0.7, sunset = 0.6, sunset_cloudy = 0.8 }.get(id, 0.0) * (1.0 - w.fog))
	_rays.visible = id in [&"partly", &"low_clear", &"low_partly", &"sunset", &"sunset_cloudy"]
	RenderingServer.global_shader_parameter_set(&"course_wind", Vector4(dir.x, dir.z, clampf(w.wind_ms / 12.0, 0.05, 1.0), clouds))
	_look = Vector4(clampf((w.firmness - 0.55) * 1.2, 0.0, 0.5), wet, 1.0 if w.snow else 0.0, _look.w)
	RenderingServer.global_shader_parameter_set(&"course_look", _look)
