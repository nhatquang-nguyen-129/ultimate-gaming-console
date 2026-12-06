# SettingsPanel — nội dung tab "Settings" trên Home.
#
# Các mục:
#   Sound effects   : 0% / 25% / 50% / 75% / 100%. Bấm A / Enter để đổi vòng,
#                     hoặc ←/→ khi mục đang được chọn. Lưu vào settings.json.
#   Display         : Full screen / Window. Lưu vào settings.json (fullscreen).
#   Start with Windows : On / Off. Ghi vào registry của Windows qua autoload AutoStart
#                     (đọc / ghi trong luồng phụ; trong lúc đó mục này hiện "…").
#   Sort Favorites by recent play : bỏ thứ tự Favorite đã tự sắp (chỉ bật khi đã tự sắp)
#   Open launcher data folder     : mở %APPDATA%\RetroDisc\ trong Explorer
#   Exit RetroDisc  : bấm 2 lần để thoát launcher (tránh bấm nhầm)
#   Dòng phiên bản ở cuối
#
# Các mục là Button nên dùng HỆ THỐNG FOCUS có sẵn của Godot (lên/xuống để chọn, A để bấm).
# Panel không hiện toast: nó phát message_requested và Home hiện giúp.
class_name SettingsPanel
extends Control

signal message_requested(text: String)

const SFX_STEPS: Array[float] = [0.0, 0.25, 0.5, 0.75, 1.0]
const EXIT_CONFIRM_TIME: float = 3.0

var _exit_confirming: bool = false

@onready var _sfx_button: Button = $VBox/SfxButton
@onready var _display_button: Button = $VBox/DisplayButton
@onready var _startup_button: Button = $VBox/StartupButton
@onready var _reset_favorites_button: Button = $VBox/ResetFavoritesButton
@onready var _open_data_button: Button = $VBox/OpenDataButton
@onready var _exit_button: Button = $VBox/ExitButton
@onready var _version_label: Label = $VBox/VersionLabel


func _ready() -> void:
	_sfx_button.pressed.connect(_change_sfx.bind(1, true))
	_sfx_button.gui_input.connect(_on_sfx_gui_input)
	_display_button.pressed.connect(_on_display_pressed)
	_startup_button.pressed.connect(_on_startup_pressed)
	_reset_favorites_button.pressed.connect(_on_reset_favorites_pressed)
	_open_data_button.pressed.connect(_on_open_data_pressed)
	_exit_button.pressed.connect(_on_exit_pressed)
	Library.library_changed.connect(_refresh)
	AutoStart.changed.connect(_on_auto_start_changed)
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	_version_label.text = "RetroDisc %s" % version
	_refresh()


# Gọi khi Home chuyển sang tab Settings: cập nhật chữ và đặt focus vào mục đầu tiên.
func open() -> void:
	_refresh()
	_sfx_button.grab_focus()


func _refresh() -> void:
	_sfx_button.text = "Sound effects:   %d%%" % roundi(Sfx.volume * 100.0)
	_display_button.text = (
		"Display:   %s" % ("Full screen" if Settings.is_fullscreen() else "Window")
	)
	var startup_state: String = "…" if AutoStart.is_busy else ("On" if AutoStart.enabled else "Off")
	_startup_button.text = "Start with Windows:   %s" % startup_state
	if not _exit_confirming:
		_exit_button.text = "Exit RetroDisc"
	_reset_favorites_button.disabled = Library.favorite_order.is_empty()


# ←/→ khi đang chọn mục Sound effects: giảm / tăng âm lượng.
func _on_sfx_gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_left"):
		_change_sfx(-1, false)
		_sfx_button.accept_event()  # không để Godot chuyển focus sang trái
	elif event.is_action_pressed("ui_right"):
		_change_sfx(1, false)
		_sfx_button.accept_event()


# step: +1 / -1 nấc. wrap: đi quá 100% thì quay về 0% (dùng khi bấm A).
func _change_sfx(step: int, wrap: bool) -> void:
	var current: int = 0
	for i in SFX_STEPS.size():
		if absf(SFX_STEPS[i] - Sfx.volume) < absf(SFX_STEPS[current] - Sfx.volume):
			current = i
	var next: int = current + step
	if wrap:
		next = posmod(next, SFX_STEPS.size())
	next = clampi(next, 0, SFX_STEPS.size() - 1)
	if next == current:
		return
	Sfx.volume = SFX_STEPS[next]
	Settings.data["audio"]["sfx"] = Sfx.volume
	Settings.save_settings()
	Sfx.play("move")  # nghe thử âm lượng mới
	_refresh()


func _on_display_pressed() -> void:
	Sfx.play("select")
	Settings.set_fullscreen(not Settings.is_fullscreen())
	_refresh()
	_display_button.grab_focus()  # đổi chế độ cửa sổ có thể làm mất focus


func _on_startup_pressed() -> void:
	if AutoStart.is_busy:
		return
	Sfx.play("select")
	AutoStart.set_enabled(not AutoStart.enabled)
	_refresh()  # hiện "…" trong lúc ghi registry


func _on_auto_start_changed(_enabled: bool, message: String) -> void:
	_refresh()
	if message != "":
		message_requested.emit(message)


func _on_reset_favorites_pressed() -> void:
	if not Library.reset_favorite_order():
		message_requested.emit(Library.last_error)
		return
	Sfx.play("select")
	message_requested.emit("Favorites are sorted by recent play again")
	_sfx_button.grab_focus()  # nút vừa bấm bị tắt nên chuyển focus đi chỗ khác


func _on_open_data_pressed() -> void:
	Sfx.play("select")
	if OS.shell_open(ProjectSettings.globalize_path("user://")) != OK:
		message_requested.emit("Could not open the launcher data folder")


# Bấm lần 1: hỏi lại. Bấm lần 2 trong vòng EXIT_CONFIRM_TIME giây: thoát launcher.
func _on_exit_pressed() -> void:
	if not _exit_confirming:
		_exit_confirming = true
		_exit_button.text = "Press again to exit RetroDisc"
		Sfx.play("move")
		get_tree().create_timer(EXIT_CONFIRM_TIME).timeout.connect(_on_exit_confirm_timeout)
		return
	Sfx.play("back")
	get_tree().quit()  # quit() = đóng chương trình (giống sys.exit() trong Python)


func _on_exit_confirm_timeout() -> void:
	_exit_confirming = false
	_refresh()
