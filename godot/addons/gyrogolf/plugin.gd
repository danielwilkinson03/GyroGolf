@tool
extends EditorPlugin

var exporter: EditorExportPlugin

func _enter_tree() -> void:
	exporter = GyroGolfExport.new()
	add_export_plugin(exporter)

func _exit_tree() -> void:
	remove_export_plugin(exporter)
	exporter = null

class GyroGolfExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "GyroGolf"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray(["gyrogolf/bin/gyrogolf-core.aar"])

	func _get_android_dependencies(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"org.java-websocket:Java-WebSocket:1.5.7",
			"androidx.webkit:webkit:1.12.1",
			"androidx.mediarouter:mediarouter:1.7.0",
		])
