# GameOptionsDialog — menu tùy chọn của một game, mở bằng nút Y / phím M / click phải trên tile.
#
# Ba trang:
#   MenuPage   : Play / Rename / Remove from Library / Close
#   RenamePage : ô sửa tên + Save / Back
#   RemovePage : hỏi xác nhận gỡ game + Remove / Keep (focus mặc định ở "Keep" cho an toàn)
#
# "Remove from Library" chỉ gỡ game khỏi launcher, KHÔNG xóa file game (xem Library.remove_game).
# Đổi tên / gỡ gọi thẳng Library; Library phát library_changed và Home tự dựng lại hàng game.
class_name GameOptionsDialog
extends Control

signal play_requested(game_id: String)
signal game_removed(title: String)
signal game_renamed(title: String)
signal closed

var _game_id: String = ""
var _game_title: String = ""

@onready var _heading: Label = $Center/Panel/VBox/Heading
@onready var _path_label: Label = $Center/Panel/VBox/PathLabel
@onready var _menu_page: VBoxContainer = $Center/Panel/VBox/MenuPage
@onready var _play_button: Button = $Center/Panel/VBox/MenuPage/PlayButton
@onready var _rename_button: Button = $Center/Panel/VBox/MenuPage/RenameButton
@onready var _remove_button: Button = $Center/Panel/VBox/MenuPage/RemoveButton
@onready var _close_button: Button = $Center/Panel/VBox/MenuPage/CloseButton
@onready var _rename_page: VBoxContainer = $Center/Panel/VBox/RenamePage
@onready var _title_edit: LineEdit = $Center/Panel/VBox/RenamePage/TitleEdit
@onready var _save_button: Button = $Center/Panel/VBox/RenamePage/Buttons/SaveButton
@onready var _rename_back_button: Button = $Center/Panel/VBox/RenamePage/Buttons/BackButton
@onready var _remove_page: VBoxContainer = $Center/Panel/VBox/RemovePage
@onready var _question: Label = $Center/Panel/VBox/RemovePage/Question
@onready
var _confirm_remove_button: Button = $Center/Panel/VBox/RemovePage/Buttons/ConfirmRemoveButton
@onready var _keep_button: Button = $Center/Panel/VBox/RemovePage/Buttons/KeepButton
@onready var _error_label: Label = $Center/Panel/VBox/ErrorLabel


func _ready() -> void:
	_play_button.pressed.connect(_on_play_pressed)
	_rename_button.pressed.connect(_show_rename)
	_remove_button.pressed.connect(_show_remove)
	_close_button.pressed.connect(close)
	_save_button.pressed.connect(_on_save_pressed)
	_rename_back_button.pressed.connect(_back_to_menu)
	_confirm_remove_button.pressed.connect(_on_confirm_remove_pressed)
	_keep_button.pressed.connect(_back_to_menu)
	# Enter trong ô tên = bấm "Save".
	_title_edit.text_submitted.connect(func(_text: String) -> void: _on_save_pressed())


# Mở menu cho một game (entry lấy từ Library.find_game).
func open(game: Dictionary) -> void:
	_game_id = game["id"]
	_game_title = game["title"]
	var launch_info: Dictionary = game.get("launch", {})
	_path_label.text = str(launch_info.get("target", ""))
	visible = true
	_show_menu(_play_button)


func close() -> void:
	visible = false
	closed.emit()


func _show_menu(focus_button: Button) -> void:
	_heading.text = _game_title
	_menu_page.visible = true
	_rename_page.visible = false
	_remove_page.visible = false
	_error_label.visible = false
	focus_button.grab_focus()


func _show_rename() -> void:
	Sfx.play("select")
	_heading.text = "Rename"
	_menu_page.visible = false
	_rename_page.visible = true
	_error_label.visible = false
	_title_edit.text = _game_title
	_title_edit.grab_focus()
	_title_edit.select_all()  # bôi đen sẵn để gõ đè tên mới


func _show_remove() -> void:
	Sfx.play("select")
	_heading.text = "Remove from Library"
	_menu_page.visible = false
	_remove_page.visible = true
	_error_label.visible = false
	_question.text = "Remove %s from the launcher?" % _game_title
	_keep_button.grab_focus()  # mặc định "Keep" để lỡ bấm nhầm cũng không mất gì


func _back_to_menu() -> void:
	Sfx.play("back")
	var focus_button: Button = _rename_button if _rename_page.visible else _remove_button
	_show_menu(focus_button)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _menu_page.visible:
		Sfx.play("back")
		close()
	else:
		_back_to_menu()


func _on_play_pressed() -> void:
	visible = false
	closed.emit()
	play_requested.emit(_game_id)


func _on_save_pressed() -> void:
	var new_title: String = _title_edit.text.strip_edges()
	if new_title == "":
		_show_error("The name cannot be empty.")
		return
	if new_title == _game_title:
		_back_to_menu()
		return
	if not Library.rename_game(_game_id, new_title):
		_show_error(
			Library.last_error if Library.last_error != "" else "Could not rename the game."
		)
		return
	Sfx.play("select")
	_game_title = new_title
	close()
	game_renamed.emit(new_title)


func _on_confirm_remove_pressed() -> void:
	if not Library.remove_game(_game_id):
		_show_error(
			Library.last_error if Library.last_error != "" else "Could not remove the game."
		)
		return
	Sfx.play("back")
	close()
	game_removed.emit(_game_title)


func _show_error(message: String) -> void:
	_error_label.text = message
	_error_label.visible = true
	Sfx.play("back")
