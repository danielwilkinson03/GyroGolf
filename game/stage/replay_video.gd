class_name ReplayVideo
extends Node
## Films a replay to an MP4 file. It draws every frame of the video in turn, however long each takes,
## so the video is smooth even on a hot phone. The phone's own encoder makes the file; see Platform.

signal progress(fraction: float)
## error: "" when the video is saved.
signal finished(error: String)

const PATH := "user://gyrogolf-replay.mp4"
const FPS := 30
## Frames waiting for the graphics chip or the encoder. A frame at full size is 8 MB.
const MOST_WAITING := 4
## Pictures drawn before filming starts, while grass and trees settle round the new camera.
const WARM_UP := 6

enum { OFF, WARMING, FILMING, ENCODING }

var _state := OFF
var _player: ReplayPlayer
var _main: StageCamera
var _screen := SubViewport.new()
var _camera := Camera3D.new()
var _caption: ReplayCaption
var _cover := CanvasLayer.new()
var _warm := 0
var _frames := 0                    ## how many the video has in all
var _drawn := 0
var _delivered := 0
var _undrawn := false               ## the last picture asked for is still to come
var _take := 0                      ## goes up with each video, so frames of a cancelled one are dropped


func _ready() -> void:
	_screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_screen.size_2d_override = Vector2i(1920, 1080)
	_screen.size_2d_override_stretch = true
	_screen.gui_disable_input = true
	_screen.add_child(_camera)
	add_child(_screen)
	# Under the menus: the video itself, instead of drawing the course twice.
	_cover.layer = 0
	_cover.visible = false
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(black)
	var picture := TextureRect.new()
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.texture = _screen.get_texture()
	_cover.add_child(picture)
	add_child(_cover)
	Platform.video_done.connect(_on_done)


func running() -> bool:
	return _state != OFF


## `player` has begun the replay. `sound`: stereo at AudioServer.get_mix_rate().
func begin(player: ReplayPlayer, main: StageCamera, caption: Dictionary, sound: PackedVector2Array) -> void:
	_player = player
	_main = main
	_take += 1
	_frames = player.plan.clock.size()   # a CameraTrack.STEP is one frame
	_drawn = 0
	_delivered = 0
	_warm = WARM_UP
	var root := main.get_viewport()
	_screen.size = _pick_size(root)
	_screen.msaa_3d = root.msaa_3d
	_screen.anisotropic_filtering_level = root.anisotropic_filtering_level
	if not Platform.start_video(PATH, _screen.size, FPS, sound, roundi(AudioServer.get_mix_rate())):
		finished.emit("This phone can't make videos.")
		return
	_caption = ReplayCaption.new(caption, true)
	_caption.theme = Kit.theme()
	_screen.add_child(_caption)
	_camera.far = main.far
	_camera.near = main.near
	_state = WARMING
	root.disable_3d = true
	Trees.film_aspect = _screen.size.aspect()
	_cover.visible = true


## Once a frame while running. `delta` is real time.
func film(delta: float) -> void:
	if _state == ENCODING or _undrawn:
		return
	if _drawn - _delivered + Platform.video_backlog() >= MOST_WAITING:
		return
	if _warm > 0:
		_warm -= 1
	else:
		if _drawn > 0:
			_player.advance(1.0 / FPS, _main, delta)
		_state = FILMING
	_camera.global_transform = _main.global_transform
	_camera.fov = _main.view_fov
	var rest := _player.replay.shot.duration()
	_caption.show_result(smoothstep(rest, rest + 0.3, _player.plan.shot_time(_player.clock)))
	_screen.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _state == FILMING:
		_undrawn = true
		_drawn += 1
		_shoot()
		progress.emit(float(_drawn) / _frames * 0.98)
		if _drawn == _frames:
			_state = ENCODING


func cancel() -> void:
	if _state == OFF:
		return
	Platform.cancel_video()
	_close()


func _exit_tree() -> void:
	cancel()


func _shoot() -> void:
	RenderingServer.frame_post_draw.connect(_fetch.bind(_take), CONNECT_ONE_SHOT)


## Reads the finished picture back without making the game wait for it, where the renderer can.
func _fetch(take: int) -> void:
	_undrawn = false
	if take != _take or _state == OFF:
		return
	var device := RenderingServer.get_rendering_device()
	if device:
		var texture := RenderingServer.texture_get_rd_texture(_screen.get_texture().get_rid())
		if device.texture_get_data_async(texture, 0, _deliver.bind(take)) == OK:
			return
	var image := _screen.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	_deliver(image.get_data(), take)


func _deliver(pixels: PackedByteArray, take: int) -> void:
	if take != _take or _state == OFF:
		return
	Platform.add_video_frame(pixels)
	_delivered += 1
	if _delivered == _frames:
		Platform.finish_video()


func _on_done(error: String) -> void:
	if _state == OFF:
		return
	_close()
	finished.emit(error)


func _close() -> void:
	_state = OFF
	_take += 1
	Trees.film_aspect = 0.0
	_cover.visible = false
	_main.get_viewport().disable_3d = false
	if _caption:
		_caption.queue_free()
		_caption = null


## Full HD, or less where the game itself already draws less to keep up.
static func _pick_size(root: Viewport) -> Vector2i:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		return Vector2i(640, 360)      # an emulator
	var size := root.get_texture().get_size()
	var lines := root.scaling_3d_scale * minf(size.x, size.y)
	return Vector2i(1920, 1080) if lines > 0.81 * minf(CourseView.MOST_LINES, minf(size.x, size.y)) else Vector2i(1280, 720)
