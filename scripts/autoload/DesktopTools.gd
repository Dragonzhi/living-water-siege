extends Node
## 桌面端录屏与封面辅助：F11 无边框全屏、F12 保存当前视口无损 PNG。
## Web / 百度 H5 不注册任何按键；所有输出都落在 build/ 或 exe 同级目录，不进仓库。

const SCREENSHOT_DIR := "screenshots"
const SCREENSHOT_PREFIX := "LivingWaterSiege"

var _capture_pending: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not _is_desktop():
		set_process_input(false)
		return
	# 记住上次 F11 的选择；首次运行保持 1280×720 窗口。
	call_deferred("_apply_saved_fullscreen")


func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed:
		return
	var code: Key = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	match code:
		KEY_F11:
			_toggle_fullscreen()
			get_viewport().set_input_as_handled()
		KEY_F12:
			_request_screenshot()
			get_viewport().set_input_as_handled()


func _is_desktop() -> bool:
	return not OS.has_feature("web") and DisplayServer.get_name() != "headless"


func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	var is_full := (
		mode == DisplayServer.WINDOW_MODE_FULLSCREEN
		or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	)
	if is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	GameState.settings["fullscreen"] = not is_full
	GameState.save_profile()


func _apply_saved_fullscreen() -> void:
	if bool(GameState.settings.get("fullscreen", false)):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _request_screenshot() -> void:
	if _capture_pending:
		return
	_capture_pending = true
	_capture_screenshot()


func _capture_screenshot() -> void:
	# 必须等本帧绘制完成，否则截到的是上一帧或空缓冲。
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	_capture_pending = false
	if image == null or image.is_empty():
		return
	var directory := _screenshot_directory()
	DirAccess.make_dir_recursive_absolute(directory)
	var stamp := Time.get_datetime_string_from_system(false, true)
	stamp = stamp.replace(":", "-").replace(" ", "_")
	var path := directory.path_join("%s_%s.png" % [SCREENSHOT_PREFIX, stamp])
	var error := image.save_png(path)
	if error != OK:
		# exe 放在只读目录时的兜底：改用 user://，仍然不进仓库。
		directory = ProjectSettings.globalize_path("user://screenshots")
		DirAccess.make_dir_recursive_absolute(directory)
		path = directory.path_join("%s_%s.png" % [SCREENSHOT_PREFIX, stamp])
		error = image.save_png(path)
	if error == OK:
		print("[截图] ", path)


func _screenshot_directory() -> String:
	# 编辑器运行时落到项目 build/screenshots（build/ 已被 .gitignore 忽略）；
	# 导出后落到 exe 同级 screenshots/，拷走 exe 也能直接取图。
	var project_root := ProjectSettings.globalize_path("res://")
	if DirAccess.dir_exists_absolute(project_root.path_join("build")):
		return project_root.path_join("build").path_join(SCREENSHOT_DIR)
	return OS.get_executable_path().get_base_dir().path_join(SCREENSHOT_DIR)
