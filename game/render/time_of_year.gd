class_name TimeOfYear
extends RefCounted
## The time of year at a course, worked out from the date and the course's place on Earth, so every phone in a
## round sees the same. Each value goes from 0 to 1; all zeros is high summer, or a place that has no seasons.

var autumn := 0.0             ## how far the leaves have turned
var bare := 0.0               ## how far they have fallen
var spring := 0.0             ## fresh green and blossom
var dormant := 0.0            ## how brown the rough and the fairways are
var sown := 0.0               ## how much of its green the mown grass keeps through the winter, unlike the rough
var evergreen := 0.0          ## share of the broadleaf trees that never change
var flowers := true

const YEAR := 365.2425


static func at(unix_time: float, lat: float, lon: float, altitude_m: float, climate: String) -> TimeOfYear:
	var s := TimeOfYear.new()
	var far := absf(lat)
	# Nearer the equator there is a wet and a dry time, but no autumn.
	var strength := smoothstep(27.0, 35.0, far)
	if climate == "tropical" or strength <= 0.0:
		return s
	var day := fposmod((unix_time + lon * 240.0) / 86400.0, YEAR)        # 240 seconds a degree: the sun's own time
	if lat < 0.0:
		day = fposmod(day + YEAR * 0.5, YEAR)
	var inland := has_cold_winters(lat, lon)
	var high := clampf(altitude_m, 0.0, 2500.0)
	# Spring comes later and autumn earlier towards the poles and up the mountains. By the sea it varies less.
	var leaf_out := clampf(100.0 + (far - 39.0) * (2.6 if inland else 1.2) + high * 0.03, 70.0, 150.0)
	var colour := clampf((298.0 if inland else 306.0) - (far - 39.0) * (2.4 if inland else 0.5) - high * 0.012, 262.0, 325.0)
	var second_half := day > 200.0
	s.autumn = smoothstep(colour - 26.0, colour + 6.0, day) if second_half else 0.0
	s.bare = (smoothstep(colour - 2.0, colour + 30.0, day) if second_half else 1.0 - smoothstep(leaf_out - 14.0, leaf_out + 12.0, day)) * strength
	# What is still up at the new year is no longer in colour, so nothing changes overnight.
	s.autumn *= strength * (1.0 - smoothstep(colour + 24.0, 365.0, day))
	s.spring = smoothstep(leaf_out - 16.0, leaf_out, day) * (1.0 - smoothstep(leaf_out + 15.0, leaf_out + 50.0, day)) * strength
	var winter := smoothstep(colour - 5.0, colour + 40.0, day) if second_half else 1.0 - smoothstep(leaf_out - 32.0, leaf_out + 4.0, day)
	# Warm-season grass turns to straw. Farther north the grass only dulls, and by a mild sea it stays green.
	var browns := lerpf(1.0, 0.6, smoothstep(40.0, 45.0, far)) if inland else 0.15
	if climate == "desert":
		browns = 0.1                                 # watered and sown again every autumn
	elif climate == "links":
		browns *= 0.7
	s.dormant = winter * browns * strength
	# Clubs in the South, Augusta first of all, sow their fairways and tees every autumn. Farther north the mown
	# grass only dulls, and the player must still see where the fairway ends.
	s.sown = lerpf(1.0, 0.6, smoothstep(35.5, 37.5, far)) if inland else 0.6
	# Live oaks in the American south, gums and olives in other mild places.
	s.evergreen = lerpf(0.6, 0.0, smoothstep(28.0, 36.0, far)) if inland else lerpf(0.6, 0.05, smoothstep(33.0, 46.0, far))
	if climate == "desert":
		s.evergreen = maxf(s.evergreen, 0.7)
	s.flowers = winter < 0.35
	return s


## Far from a warm ocean the winter is cold enough to brown the grass: most of North America, eastern Europe and Asia.
static func has_cold_winters(lat: float, lon: float) -> bool:
	return lat > 0.0 and ((lon > -117.0 and lon < -52.0) or (lon > 16.0 and lon < 150.0))


## How much of its shade a tree of this CourseData kind has lost.
func thinned(kind: int) -> float:
	return bare * (1.0 - evergreen) * {0: 1.0, 3: Trees.BUSHES_THAT_CHANGE}.get(kind, 0.0)


func publish() -> void:
	RenderingServer.global_shader_parameter_set(&"course_season", Vector4(autumn, bare, spring, dormant))
	RenderingServer.global_shader_parameter_set(&"course_sown", sown)
	RenderingServer.global_shader_parameter_set(&"course_evergreen", evergreen)
