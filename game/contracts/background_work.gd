class_name BackgroundWork
extends Node
## Runs slow work on a worker thread without holding up the screen. Add it as a child of whatever
## needs the work: Godot crashes if the app closes while a thread still runs, so this waits for it.

var _tasks: Array[int] = []


## Awaitable.
func run(work: Callable) -> void:
	# High priority: the rest queue behind the engine preparing shaders, which can take many seconds.
	var id := WorkerThreadPool.add_task(work, true)
	_tasks.append(id)
	# Always at least one frame, so callers see the same order whether the work is quick or slow.
	await get_tree().process_frame
	# Gone from the list: already waited for below, when this moved to another place in the tree.
	while id in _tasks and not WorkerThreadPool.is_task_completed(id):
		await get_tree().process_frame
	if id in _tasks:
		_tasks.erase(id)
		WorkerThreadPool.wait_for_task_completion(id)


func _exit_tree() -> void:
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
