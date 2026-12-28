@tool
extends EditorPlugin
## Adds the native plugin to Android exports. Build it first with tools/build-plugin.sh.

var _export: AndroidExport


func _enter_tree() -> void:
	_export = AndroidExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)


class AndroidExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "GyroGolfPhone"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return ["gyrogolf/bin/gyrogolf.aar"]

	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return ["com.google.android.gms:play-services-code-scanner:16.1.0"]

	## Links like gyrogolf://join?... open the game.
	func _get_android_manifest_activity_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
		return """
			<intent-filter>
				<action android:name="android.intent.action.VIEW" />
				<category android:name="android.intent.category.DEFAULT" />
				<category android:name="android.intent.category.BROWSABLE" />
				<data android:scheme="gyrogolf" android:host="join" />
			</intent-filter>
		"""
