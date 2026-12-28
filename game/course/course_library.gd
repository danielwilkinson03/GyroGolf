class_name CourseLibrary
extends Node
## Courses saved on this phone, and finding and importing new ones. STUB: only the demo course.
## Owned by the course-import piece. Never blocks the screen: long work runs on worker threads.

signal import_progress(fraction: float, message: String)


## [{id, name, place, holes: int, par: int, builtin: bool}]
func list() -> Array[Dictionary]:
	return [{ id = "demo", name = "GyroGolf Links", place = "Practice course", holes = 3, par = 12, builtin = true }]


## Awaitable. Null if it is missing or damaged.
func load_course(id: String) -> CourseData:
	await get_tree().process_frame
	return DemoCourse.build() if id == "demo" else null


## Awaitable. {ok, error, results: [{ref, name, place, lat, lon}]}
func search(_text: String) -> Dictionary:
	await get_tree().process_frame
	return { ok = false, error = "Course search isn't built yet.", results = [] }


## Awaitable; `hit` is one of the search results. {ok, error, id}
func import_course(_hit: Dictionary) -> Dictionary:
	await get_tree().process_frame
	return { ok = false, error = "Course import isn't built yet.", id = "" }


func cancel_import() -> void:
	pass


## Saves a course received from another phone.
func store(_course: CourseData) -> bool:
	return false


func remove(_id: String) -> void:
	pass
