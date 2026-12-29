extends TestCase
## The time of year at a course follows the real date and the course's place on Earth.


func _on(date: String, lat: float, lon := -96.0, climate := "parkland", high := 200.0) -> TimeOfYear:
	return TimeOfYear.at(Time.get_unix_time_from_datetime_string(date + "T12:00:00"), lat, lon, high, climate)


func test_four_seasons_in_the_north() -> void:
	var summer := _on("2026-07-10", 40.0)
	check(summer.autumn + summer.bare + summer.spring + summer.dormant < 0.01, "July is plain summer")
	check(summer.flowers, "flowers in July")
	var autumn := _on("2026-10-24", 40.0)
	check(autumn.autumn > 0.6 and autumn.bare < 0.6, "coloured leaves in October: %.2f, fallen %.2f" % [autumn.autumn, autumn.bare])
	var winter := _on("2026-01-15", 40.0)
	check(winter.bare > 0.95 and winter.dormant > 0.5 and not winter.flowers, "bare trees and brown grass in January")
	check(_on("2026-04-20", 40.0).spring > 0.5, "fresh leaves in April")


func test_the_south_is_half_a_year_apart() -> void:
	check(_on("2026-07-10", -38.0, 145.0).bare > 0.9, "July is winter in the south")
	check(_on("2026-01-10", -38.0, 145.0).bare < 0.05, "January is summer in the south")
	check(_on("2026-05-10", -38.0, 145.0).autumn > 0.5, "May is autumn in the south")


func test_warm_places_have_no_winter() -> void:
	for month in range(1, 13):
		for lat: float in [0.0, 20.0, -20.0, 26.0]:
			var s := _on("2026-%02d-15" % month, lat)
			check(s.autumn + s.bare + s.dormant < 0.01, "no season at %d in month %d" % [lat, month])
		check(_on("2026-%02d-15" % month, 40.0, -96.0, "tropical").bare == 0.0, "none where it is tropical")


func test_grass_stays_green_by_a_mild_sea_and_in_the_desert() -> void:
	check(_on("2026-01-15", 56.0, -3.0, "links", 5.0).dormant < 0.2, "Scottish links stay green")
	check(_on("2026-01-15", 33.5, -112.0, "desert").dormant < 0.15, "desert courses are sown again")
	var georgia := _on("2026-01-15", 33.5, -82.0)
	check(georgia.dormant > 0.5 and georgia.sown > 0.99, "Georgia's rough goes brown, its fairways are sown")
	check(_on("2026-01-15", 39.0, -96.0).sown < 0.01, "Kansas leaves its fairways to the winter")


func test_nothing_jumps_from_one_day_to_the_next() -> void:
	var start := Time.get_unix_time_from_datetime_string("2026-01-01T12:00:00")
	for lat: float in [31.0, 40.0, 52.0, 61.0, -38.0]:
		var before := TimeOfYear.at(start, lat, -96.0, 200.0, "parkland")
		for day in range(1, 740):
			var s := TimeOfYear.at(start + day * 86400.0, lat, -96.0, 200.0, "parkland")
			for name: String in ["autumn", "bare", "spring", "dormant"]:
				var value: float = s.get(name)
				check(value >= 0.0 and value <= 1.0, "%s in range" % name)
				# Leaves that are already on the ground may change colour unseen.
				if name != "autumn" or s.bare < 0.95:
					check(absf(value - before.get(name)) < 0.13, "%s at %d jumps on day %d" % [name, lat, day])
			before = s
