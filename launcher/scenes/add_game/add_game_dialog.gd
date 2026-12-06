# AddGameDialog — hộp thoại "Add Game" mở từ card [ + ] ở Home (CLAUDE.md mục 5.2, 8.1).
#
# Hai trang:
#   ChoicePage  : chọn cách thêm game: "Choose an .exe file" / "Install from disc" / "Cancel"
#   ConfirmPage : xác nhận file .exe đã chọn + sửa tên game → "Add to Library"
#
# Điều khiển: các nút là Button nên dùng HỆ THỐNG FOCUS có sẵn của Godot:
# mũi tên / D-pad di chuyển giữa các nút, Enter / A để bấm. Không cần tự viết logic.
#
# Ghi chú cho người quen Python: dialog không tự đóng Home hay gọi Home. Nó chỉ phát signal
# (game_added, closed) và Home quyết định làm gì tiếp, giống truyền callback.
class_name AddGameDialog
extends Control

signal game_added(entry: Dictionary)
signal closed

var _selected_path: String = ""
var _opened_from_choice: bool = false

@onready var _heading: Label = $Center/Panel/VBox/Heading
@onready var _choice_page: VBoxContainer = $Center/Panel/VBox/ChoicePage
@onready var _exe_button: Button = $Center/Panel/VBox/ChoicePage/ExeButton
@onready var _disc_button: Button = $Center/Panel/VBox/ChoicePage/DiscButton
@onready var _cancel_button: Button = $Center/Panel/VBox/ChoicePage/CancelButton
@onready var _hint_label: Label = $Center/Panel/VBox/ChoicePage/HintLabel
@onready var _confirm_page: VBoxContainer = $Center/Panel/VBox/ConfirmPage
@onready var _path_label: Label = $Center/Panel/VBox/ConfirmPage/PathLabel
@onready var _title_edit: LineEdit = $Center/Panel/VBox/ConfirmPage/TitleEdit
@onready var _error_label: Label = $Center/Panel/VBox/ConfirmPage/ErrorLabel
@onready var _add_button: Button = $Center/Panel/VBox/ConfirmPage/Buttons/AddButton
@onready var _back_button: Button = $Center/Panel/VBox/ConfirmPage/Buttons/BackButton
@onready var _file_dialog: FileDialog = $FileDialog


func _ready() -> void:
	_exe_button.pressed.connect(_on_exe_pressed)
	_disc_button.pressed.connect(_on_disc_pressed)
	_cancel_button.pressed.connect(close)
	_add_button.pressed.connect(_on_add_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_file_dialog.file_selected.connect(_on_file_selected)
	# Enter trong ô tên game = bấm "Add to Library".
	_title_edit.text_submitted.connect(func(_text: String) -> void: _on_add_pressed())


# Mở dialog ở trang chọn cách thêm game.
func open() -> void:
	visible = true
	_opened_from_choice = true
	_show_choice()


# Mở thẳng trang xác nhận với một file .exe có sẵn (ví dụ khi kéo thả file vào cửa sổ).
func open_with_exe(path: String) -> void:
	visible = true
	_opened_from_choice = false
	_show_confirm(path)


func close() -> void:
	visible = false
	closed.emit()


# Tên mặc định = tên thư mục chứa exe ("C:/Games/Age of Empires II/empires2.exe" -> "Age of Empires II").
static func default_title(path: String) -> String:
	var folder_name: String = path.get_base_dir().get_file()
	if folder_name == "" or folder_name.ends_with(":"):
		return path.get_file().get_basename()
	return folder_name


func _show_choice() -> void:
	_heading.text = "Add Game"
	_choice_page.visible = true
	_confirm_page.visible = false
	_hint_label.text = "Tip: you can also drag an .exe file onto the launcher window."
	_exe_button.grab_focus()  # đặt focus để dùng được bằng bàn phím / gamepad ngay


func _show_confirm(path: String) -> void:
	_selected_path = path.replace("\\", "/")
	_heading.text = "Add Game"
	_choice_page.visible = false
	_confirm_page.visible = true
	_error_label.visible = false
	_path_label.text = _selected_path
	_title_edit.text = default_title(_selected_path)
	_add_button.grab_focus()


# _unhandled_input nhận phím/nút mà các Button chưa xử lý. Ở đây bắt "quay lại".
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()  # không cho sự kiện này đi tiếp
	Sfx.play("back")
	if _confirm_page.visible and _opened_from_choice:
		_show_choice()
	else:
		close()


func _on_exe_pressed() -> void:
	Sfx.play("select")
	# Hộp thoại chọn file của Windows (use_native_dialog = true trong .tscn). Cần chuột.
	_file_dialog.popup_centered()


func _on_file_selected(path: String) -> void:
	_show_confirm(path)


func _on_disc_pressed() -> void:
	Sfx.play("select")
	_hint_label.text = "Installing from disc is coming in Phase 3."


func _on_back_pressed() -> void:
	Sfx.play("back")
	if _opened_from_choice:
		_show_choice()
	else:
		close()


func _on_add_pressed() -> void:
	var title: String = _title_edit.text.strip_edges()
	if title == "":
		title = default_title(_selected_path)
	if not FileAccess.file_exists(_selected_path):
		_show_error("This file no longer exists.")
		return
	var entry: Dictionary = Library.add_game(title, _selected_path)
	if entry.is_empty():
		_show_error(Library.last_error)
		return
	Sfx.play("select")
	visible = false
	game_added.emit(entry)
	closed.emit()


func _show_error(message: String) -> void:
	_error_label.text = message
	_error_label.visible = true
	Sfx.play("back")
