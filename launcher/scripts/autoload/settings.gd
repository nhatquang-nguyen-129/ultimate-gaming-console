# Settings — autoload đọc/ghi settings.json (CLAUDE.md mục 6.3).
#
# File nằm ở user://settings.json. Vì project bật "custom user dir", trên Windows
# user:// chính là %APPDATA%\RetroDisc\ (ví dụ C:\Users\<tên>\AppData\Roaming\RetroDisc\).
# Lần chạy đầu sẽ tự tạo file với giá trị mặc định để bạn dễ tìm và sửa.
#
# Cách dùng: Settings.library_dir(), Settings.sfx_volume(), Settings.set_fullscreen(true)
extends Node

signal settings_changed

const SETTINGS_PATH: String = "user://settings.json"
const DEFAULT_LIBRARY_PATH: String = "user://library"

# Giá trị mặc định. File settings.json chỉ cần ghi những gì muốn đổi.
const DEFAULTS: Dictionary = {
	"format_version": 1,
	"library_path": "",  # rỗng = dùng DEFAULT_LIBRARY_PATH
	"disc_drives": [],  # rỗng = tự phát hiện ổ đĩa quang (Giai đoạn 3)
	"scan_folders": [],  # thư mục để quét tìm game (Giai đoạn 2b)
	"audio": {"music": 0.6, "sfx": 0.8},
	"fullscreen": true,  # false = cửa sổ thường (tiện khi đang phát triển)
}

# Toàn bộ cài đặt hiện tại (đã gộp mặc định + file).
var data: Dictionary = {}
# Lỗi gần nhất (để Home hiện toast), rỗng nếu không có lỗi.
var last_error: String = ""


func _ready() -> void:
	load_settings()
	# call_deferred: đợi cửa sổ chính sẵn sàng (cuối frame đầu tiên) rồi mới đổi chế độ hiển thị.
	apply_window_mode.call_deferred()


func load_settings() -> void:
	data = DEFAULTS.duplicate(true)  # duplicate(true) = deepcopy
	if not FileAccess.file_exists(SETTINGS_PATH):
		save_settings()  # tạo file mặc định
		return
	var parsed: Variant = JsonFile.read(SETTINGS_PATH)
	if parsed is Dictionary:
		_merge(data, parsed)
	else:
		last_error = "settings.json could not be read, using default settings"
		push_warning(last_error)


func save_settings() -> bool:
	var error: Error = JsonFile.write(SETTINGS_PATH, data)
	if error != OK:
		last_error = "Could not save settings (error %d)" % error
		push_warning(last_error)
		return false
	settings_changed.emit()
	return true


# Đường dẫn TUYỆT ĐỐI tới thư mục thư viện, dùng dấu "/".
func library_dir() -> String:
	var path: String = str(data.get("library_path", "")).strip_edges()
	if path == "":
		path = DEFAULT_LIBRARY_PATH
	# globalize_path đổi "user://..." thành đường dẫn thật trên ổ cứng.
	return ProjectSettings.globalize_path(path).replace("\\", "/")


func is_fullscreen() -> bool:
	return bool(data.get("fullscreen", true))


# Bật / tắt toàn màn hình, áp dụng ngay và lưu vào settings.json.
func set_fullscreen(enabled: bool) -> void:
	data["fullscreen"] = enabled
	apply_window_mode()
	save_settings()


# MODE_FULLSCREEN của Godot là toàn màn hình kiểu "borderless": chuyển qua lại với game
# nhanh hơn chế độ độc quyền (MODE_EXCLUSIVE_FULLSCREEN).
func apply_window_mode() -> void:
	var window: Window = get_window()
	if window.mode == Window.MODE_MINIMIZED:
		return  # đang chơi game (launcher thu nhỏ): GameRunner sẽ khôi phục sau
	window.mode = Window.MODE_FULLSCREEN if is_fullscreen() else Window.MODE_WINDOWED


func sfx_volume() -> float:
	var audio: Dictionary = data.get("audio", {})
	return float(audio.get("sfx", 0.8))


# Gộp "override" vào "base": khóa nào là Dictionary ở cả hai bên thì gộp sâu vào trong.
func _merge(base: Dictionary, override: Dictionary) -> void:
	for key: Variant in override:
		if base.get(key) is Dictionary and override[key] is Dictionary:
			_merge(base[key], override[key])
		else:
			base[key] = override[key]
