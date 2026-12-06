# SettingsPanel — nội dung tab "Settings" trên Home (bản tối thiểu, mở rộng ở Giai đoạn 5).
#
# Các mục:
#   Sound effects   : 0% / 25% / 50% / 75% / 100%. Bấm A / Enter để đổi vòng,
#                     hoặc ←/→ khi mục đang được chọn. Lưu vào settings.json.
#   Sort Favorites by recent play : bỏ thứ tự Favorite đã tự sắp (chỉ bật khi đã tự sắp)
#   Open launcher data folder     : mở %APPDATA%\RetroDisc\ trong Explorer
#   Dòng phiên bản ở cuối
#
# Các mục là Button nên dùng HỆ THỐNG FOCUS có sẵn của Godot (lên/xuống để chọn, A để bấm).
# Panel không hiện toast: nó phát message_requested và Home hiện giúp.
class_name SettingsPanel
extends Control

signal message_requested(text: String)

const SFX_STEPS: Array[float] = [0.0, 0.25, 0.5, 0.75, 1.0]

@onready var _sfx_button: Button = $VBox/SfxButton
@onready var _reset_favorites_button: Button = $VBox/ResetFavoritesButton
@onready var _open_data_button: Button = $VBox/OpenDataButton
@onready var _version_label: Label = $VBox/VersionLabel


func _ready() -> void:
	_sfx_button.pressed.connect(_change_sfx.bind(1, true))
	_sfx_button.gui_input.connect(_on_sfx_gui_input)
	_reset_favorites_button.pressed.connect(_on_reset_favorites_pressed)
	_open_data_button.pressed.connect(_on_open_data_pressed)
	Library.library_changed.connect(_refresh)
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	_version_label.text = "RetroDisc %s" % version
	_refresh()


# Gọi khi Home chuyển sang tab Settings: cập nhật chữ và đặt focus vào mục đầu tiên.
func open() -> void:
	_refresh()
	_sfx_button.grab_focus()


func _refresh() -> void:
	_sfx_button.text = "Sound effects:   %d%%" % roundi(Sfx.volume * 100.0)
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
