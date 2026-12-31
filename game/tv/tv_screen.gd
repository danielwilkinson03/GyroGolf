class_name TvScreen
extends Node
## The TV's own widescreen picture, while the phone is only the remote. The course moves in here, with
## `hud` over it, and every finished picture goes to the TV through Platform.

const SIZE := Vector2i(1920, 1080)
## Everything on the TV is drawn this much bigger, to read from the sofa.
const SCALE := 1.15
## Pictures on their way to the TV at once. More would only make it lag behind the phone.
const MOST_WAITING := 2
const REPORT_SECONDS := 10.0

var on := false
var screen := SubViewport.new()
var hud: TvHud

var _packer := SubViewport.new()       ## see tv_pack.gdshader
var _fetching := 0                     ## pictures asked of the graphics chip that have yet to come
var _sent := 0
var _since := 0


func _init(ui: GameUi) -> void:
	hud = TvHud.new(ui)
	screen.gui_disable_input = true
	_packer.gui_disable_input = true
	# A viewport is drawn before the one it is in, so the packer gets this frame's picture, not the last one.
	_packer.add_child(screen)
	screen.add_child(hud)
	var sheet := ColorRect.new()
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheet.material = ShaderMaterial.new()
	sheet.material.shader = preload("tv_pack.gdshader")
	_packer.add_child(sheet)
	sheet.material.set_shader_parameter(&"picture", screen.get_texture())
	_packer.transparent_bg = true
	_sleep()
	add_child(_packer)


func _ready() -> void:
	RenderingServer.frame_post_draw.connect(_fetch)


## The game starts again after a backup is restored, and a picture without a sender would stay on the TV.
func _exit_tree() -> void:
	if on:
		stop()


func start() -> void:
	# OpenGL means an emulator drawing on the processor, which can't keep up with a full picture.
	var size := SIZE if RenderingServer.get_rendering_device() else SIZE / 3
	screen.size = size
	screen.size_2d_override = Vector2i(Vector2(SIZE) / SCALE)
	screen.size_2d_override_stretch = true
	screen.msaa_3d = get_viewport().msaa_3d
	screen.anisotropic_filtering_level = get_viewport().anisotropic_filtering_level
	_packer.size = Vector2i(size.x / 4, size.y * 3 / 2)
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_packer.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	on = true
	_sent = 0
	_since = Time.get_ticks_msec()
	hud.wake()
	Platform.start_tv(size)


func stop() -> void:
	on = false
	Platform.stop_tv()
	hud.rest()
	_sleep()


func _sleep() -> void:
	screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_packer.render_target_update_mode = SubViewport.UPDATE_DISABLED


## Reads the finished picture back without making the game wait for it, where the renderer can.
func _fetch() -> void:
	if not on or _fetching + Platform.tv_backlog() >= MOST_WAITING:
		return
	var device := RenderingServer.get_rendering_device()
	if device:
		var texture := RenderingServer.texture_get_rd_texture(_packer.get_texture().get_rid())
		if device.texture_get_data_async(texture, 0, _deliver) == OK:
			_fetching += 1
		return
	var image := _packer.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	_fetching += 1
	_deliver(image.get_data())


func _deliver(frame: PackedByteArray) -> void:
	_fetching -= 1
	if not on:
		return
	Platform.add_tv_frame(frame)
	_sent += 1
	var seconds := (Time.get_ticks_msec() - _since) / 1000.0
	if seconds >= REPORT_SECONDS:
		Platform.log_line("tv", "%.0f pictures a second" % (_sent / seconds))
		_sent = 0
		_since = Time.get_ticks_msec()
