# AddGameDialog — hộp thoại "Add Game" mở từ card [ + ] ở Home (CLAUDE.md mục 5.2, 8.1).
#
# Ba trang:
#   ChoicePage  : "Find installed games" / "Choose an .exe file" / "Install from disc" / "Cancel"
#   FoundPage   : danh sách game GameFinder tìm được (shortcut + quét thư mục), chọn bằng gamepad
#   ConfirmPage : xác nhận file .exe + sửa tên game → "Add to Library"
#
# Điều khiển: các nút là Button nên dùng HỆ THỐNG FOCUS có sẵn của Godot:
# mũi tên / D-pad di chuyển giữa các nút, Enter / A để bấm. Không cần tự viết logic.
#
# Ghi chú cho người quen Python: dialog không gọi Home. Nó chỉ phát signal
# (game_added, closed) và Home quyết định làm gì tiếp, giống truyền callback.
class_name AddGameDialog
extends Control

signal game_added(entry: Dictionary)
signal closed

enum Page { NONE, CHOICE, FOUND, CONFIRM }

# Thông tin game đang chờ xác nhận (từ shortcut có thể có sẵn tham số và thư mục làm việc).
var _selected_path: String = ""
var _selected_args: Array = []
var _selected_working_dir: String = ""
# Trang sẽ quay về khi bấm Back ở trang xác nhận (NONE = đóng dialog).
var _confirm_return_page: Page = Page.NONE
var _found_results: Array = []

@onready var _heading: Label = $Center/Panel/VBox/Heading
@onready var _choice_page: VBoxContainer = $Center/Panel/VBox/ChoicePage
@onready var _find_button: Button = $Center/Panel/VBox/ChoicePage/FindButton
@onready var _exe_button: Button = $Center/Panel/VBox/ChoicePage/ExeButton
@onready var _disc_button: Button = $Center/Panel/VBox/ChoicePage/DiscButton
@onready var _cancel_button: Button = $Center/Panel/VBox/ChoicePage/CancelButton
@onready var _hint_label: Label = $Center/Panel/VBox/ChoicePage/HintLabel
@onready var _found_page: VBoxContainer = $Center/Panel/VBox/FoundPage
@onready var _status_label: Label = $Center/Panel/VBox/FoundPage/StatusLabel
@onready var _result_list: VBoxContainer = $Center/Panel/VBox/FoundPage/Scroll/ResultList
@onready var _detail_label: Label = $Center/Panel/VBox/FoundPage/DetailLabel
@onready var _found_back_button: Button = $Center/Panel/VBox/FoundPage/FoundBackButton
@onready var _confirm_page: VBoxContainer = $Center/Panel/VBox/ConfirmPage
@onready var _path_label: Label = $Center/Panel/VBox/ConfirmPage/PathLabel
@onready var _title_edit: LineEdit = $Center/Panel/VBox/ConfirmPage/TitleEdit
@onready var _error_label: Label = $Center/Panel/VBox/ConfirmPage/ErrorLabel
@onready var _add_button: Button = $Center/Panel/VBox/ConfirmPage/Buttons/AddButton
@onready var _back_button: Button = $Center/Panel/VBox/ConfirmPage/Buttons/BackButton
@onready var _file_dialog: FileDialog = $FileDialog


func _ready() -> void:
	_find_button.pressed.connect(_on_find_pressed)
	_exe_button.pressed.connect(_on_exe_pressed)
	_disc_button.pressed.connect(_on_disc_pressed)
	_cancel_button.pressed.connect(close)
	_found_back_button.pressed.connect(_on_found_back_pressed)
	_add_button.pressed.connect(_on_add_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_file_dialog.file_selected.connect(_on_file_selected)
	GameFinder.search_finished.connect(_on_search_finished)
	# Enter trong ô tên game = bấm "Add to Library".
	_title_edit.text_submitted.connect(func(_text: String) -> void: _on_add_pressed())


# Mở dialog ở trang chọn cách thêm game.
func open() -> void:
	visible = true
	_show_choice(_find_button)


# Mở thẳng trang xác nhận với một file .exe có sẵn (ví dụ khi kéo thả file vào cửa sổ).
func open_with_exe(path: String) -> void:
	visible = true
	_show_confirm(path, default_title(path), [], "", Page.NONE)


func close() -> void:
	visible = false
	closed.emit()


# Tên mặc định = tên thư mục chứa exe:
#   "C:/Games/Age of Empires II/empires2.exe" -> "Age of Empires II"
static func default_title(path: String) -> String:
	var folder_name: String = path.get_base_dir().get_file()
	if folder_name == "" or folder_name.ends_with(":"):
		return path.get_file().get_basename()
	return folder_name


# --- Chuyển trang ----------------------------------------------------------------


func _show_page(page: Page) -> void:
	_choice_page.visible = page == Page.CHOICE
	_found_page.visible = page == Page.FOUND
	_confirm_page.visible = page == Page.CONFIRM


func _show_choice(focus_button: Button) -> void:
	_heading.text = "Add Game"
	_hint_label.text = "Tip: you can also drag an .exe file onto the launcher window."
	_show_page(Page.CHOICE)
	focus_button.grab_focus()  # đặt focus để dùng được bằng bàn phím / gamepad ngay


func _show_found() -> void:
	_heading.text = "Installed Games"
	_show_page(Page.FOUND)
	# Quay lại từ trang xác nhận: focus lại kết quả đầu tiên nếu có.
	if _result_list.get_child_count() > 0:
		(_result_list.get_child(0) as Button).grab_focus()
	else:
		_found_back_button.grab_focus()


func _show_confirm(
	path: String, title: String, args: Array, working_dir: String, return_page: Page
) -> void:
	_selected_path = path.replace("\\", "/")
	_selected_args = args
	_selected_working_dir = working_dir
	_confirm_return_page = return_page
	_heading.text = "Add Game"
	_show_page(Page.CONFIRM)
	_error_label.visible = false
	_path_label.text = _selected_path
	_title_edit.text = title
	_add_button.grab_focus()


# _unhandled_input nhận phím/nút mà các Button chưa xử lý. Ở đây bắt "quay lại".
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()  # không cho sự kiện này đi tiếp
	if _confirm_page.visible:
		_on_back_pressed()
	elif _found_page.visible:
		_on_found_back_pressed()
	else:
		Sfx.play("back")
		close()


# --- Trang chọn cách thêm ----------------------------------------------------------


func _on_find_pressed() -> void:
	Sfx.play("select")
	_clear_results()
	_status_label.text = "Searching your shortcuts and game folders…"
	_detail_label.text = ""
	_show_found()
	GameFinder.search()


func _on_exe_pressed() -> void:
	Sfx.play("select")
	# Hộp thoại chọn file của Windows (use_native_dialog = true trong .tscn). Cần chuột.
	_file_dialog.popup_centered()


func _on_file_selected(path: String) -> void:
	_show_confirm(path, default_title(path), [], "", Page.CHOICE)


func _on_disc_pressed() -> void:
	Sfx.play("select")
	_hint_label.text = "Installing from disc is coming in Phase 3."


# --- Trang kết quả tìm kiếm ---------------------------------------------------------


func _on_search_finished(results: Array) -> void:
	if not visible or not _found_page.visible:
		return  # người dùng đã rời trang trong lúc chờ
	_found_results = results
	_clear_results()
	if results.is_empty():
		_status_label.text = (
			'No new programs found. Add your game folders to "scan_folders" in settings.json, '
			+ "or go back and choose an .exe file."
		)
		_found_back_button.grab_focus()
		return
	_status_label.text = (
		"Found %d programs. Likely games are listed first. Pick one to add it to your library."
		% results.size()
	)
	# Tạo nút bằng code vì số lượng kết quả thay đổi mỗi lần tìm.
	for i in results.size():
		var item: Dictionary = results[i]
		var button := Button.new()
		button.text = item["title"]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.clip_text = true
		button.pressed.connect(_on_result_pressed.bind(i))
		# Khi nút được focus (gamepad) hoặc rê chuột: hiện đường dẫn bên dưới danh sách.
		button.focus_entered.connect(_show_result_detail.bind(i))
		button.mouse_entered.connect(_show_result_detail.bind(i))
		_result_list.add_child(button)
	(_result_list.get_child(0) as Button).grab_focus()


func _show_result_detail(index: int) -> void:
	var item: Dictionary = _found_results[index]
	var source: String = "Shortcut" if item["source"] == "shortcut" else "Game folder"
	_detail_label.text = "%s   •   %s" % [source, item["target"]]


func _on_result_pressed(index: int) -> void:
	Sfx.play("select")
	var item: Dictionary = _found_results[index]
	_show_confirm(item["target"], item["title"], item["args"], item["working_dir"], Page.FOUND)


func _on_found_back_pressed() -> void:
	Sfx.play("back")
	_show_choice(_find_button)


func _clear_results() -> void:
	for child: Node in _result_list.get_children():
		_result_list.remove_child(child)
		child.queue_free()


# --- Trang xác nhận ----------------------------------------------------------------


func _on_back_pressed() -> void:
	Sfx.play("back")
	match _confirm_return_page:
		Page.FOUND:
			_show_found()
		Page.CHOICE:
			_show_choice(_exe_button)
		_:
			close()


func _on_add_pressed() -> void:
	var title: String = _title_edit.text.strip_edges()
	if title == "":
		title = default_title(_selected_path)
	if not FileAccess.file_exists(_selected_path):
		_show_error("This file no longer exists.")
		return
	var entry: Dictionary = Library.add_game(
		title, _selected_path, _selected_args, _selected_working_dir
	)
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
