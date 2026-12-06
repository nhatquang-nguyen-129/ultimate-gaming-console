# AddGameDialog — hộp thoại "Add Game" mở từ card [ + ] ở Home (CLAUDE.md mục 5.2, 8.1).
#
# Bốn trang:
#   ChoicePage  : "Find installed games" / "Choose an .exe file" / "Install from disc" / "Cancel"
#   FoundPage   : danh sách game GameFinder tìm được (shortcut + quét thư mục), chọn bằng gamepad
#   ConfirmPage : xác nhận file .exe + sửa tên game → "Add to Library"
#   DiscPage    : cài từ đĩa, gồm 3 bước (DiscStep):
#                 WAIT       "Please insert a game disc"            [Open Tray] [Cancel]
#                 READY      "Disc detected: <tên đĩa>"             [Run Setup] [Open Disc] ...
#                 INSTALLING "Waiting for installation…"            [Done Installing] ...
#                 Bấm "Done Installing" → FoundPage chỉ liệt kê shortcut MỚI tạo trong lúc cài.
#                 Launcher KHÔNG tự cài gì: người dùng tự chạy bộ cài của game (CLAUDE.md mục 1).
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

enum Page { NONE, CHOICE, FOUND, CONFIRM, DISC }
enum DiscStep { WAIT, READY, INSTALLING }

# Lùi mốc thời gian một chút khi bắt đầu chờ cài, phòng đồng hồ lệch vài giây.
const INSTALL_SINCE_MARGIN_SEC: int = 10

# Thông tin game đang chờ xác nhận (từ shortcut có thể có sẵn tham số và thư mục làm việc).
var _selected_path: String = ""
var _selected_args: Array = []
var _selected_working_dir: String = ""
# Trang sẽ quay về khi bấm Back ở trang xác nhận (NONE = đóng dialog).
var _confirm_return_page: Page = Page.NONE
var _found_results: Array = []
# Bấm Back ở FoundPage / sau khi chọn file trong hộp thoại Windows thì quay về trang nào.
var _found_return_page: Page = Page.CHOICE
var _file_return_page: Page = Page.CHOICE
# Trạng thái luồng cài từ đĩa.
var _disc_step: DiscStep = DiscStep.WAIT
var _disc_drive: String = ""
var _install_since: int = 0  # mốc unix (UTC) bắt đầu chờ cài, để lọc shortcut mới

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
@onready var _disc_page: VBoxContainer = $Center/Panel/VBox/DiscPage
@onready var _disc_status: Label = $Center/Panel/VBox/DiscPage/DiscStatus
@onready var _disc_detail: Label = $Center/Panel/VBox/DiscPage/DiscDetail
@onready var _run_setup_button: Button = $Center/Panel/VBox/DiscPage/RunSetupButton
@onready var _open_disc_button: Button = $Center/Panel/VBox/DiscPage/OpenDiscButton
@onready var _done_button: Button = $Center/Panel/VBox/DiscPage/DoneButton
@onready var _disc_exe_button: Button = $Center/Panel/VBox/DiscPage/DiscExeButton
@onready var _tray_button: Button = $Center/Panel/VBox/DiscPage/TrayButton
@onready var _disc_cancel_button: Button = $Center/Panel/VBox/DiscPage/DiscCancelButton
@onready var _file_dialog: FileDialog = $FileDialog


func _ready() -> void:
	_find_button.pressed.connect(_on_find_pressed)
	_exe_button.pressed.connect(_on_exe_pressed)
	_disc_button.pressed.connect(_on_disc_pressed)
	_cancel_button.pressed.connect(close)
	_found_back_button.pressed.connect(_on_found_back_pressed)
	_add_button.pressed.connect(_on_add_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_run_setup_button.pressed.connect(_on_run_setup_pressed)
	_open_disc_button.pressed.connect(_on_open_disc_pressed)
	_done_button.pressed.connect(_on_done_installing_pressed)
	_disc_exe_button.pressed.connect(_open_file_dialog.bind(Page.DISC))
	_tray_button.pressed.connect(_on_tray_pressed)
	_disc_cancel_button.pressed.connect(_on_disc_cancel_pressed)
	_file_dialog.file_selected.connect(_on_file_selected)
	GameFinder.search_finished.connect(_on_search_finished)
	DiscWatcher.disc_inserted.connect(_on_disc_inserted)
	DiscWatcher.disc_removed.connect(_on_disc_removed)
	DiscWatcher.drives_changed.connect(_on_drives_changed)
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
	_disc_page.visible = page == Page.DISC


func _show_choice(focus_button: Button) -> void:
	_heading.text = "Add Game"
	_hint_label.text = "Tip: you can also drag an .exe file onto the launcher window."
	_show_page(Page.CHOICE)
	focus_button.grab_focus()  # đặt focus để dùng được bằng bàn phím / gamepad ngay


func _show_found() -> void:
	_heading.text = "New Games" if _found_return_page == Page.DISC else "Installed Games"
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
	if not visible:
		return
	# Phím T / nút View: mở khay khi đang ở trang cài từ đĩa.
	if event.is_action_pressed("eject") and _disc_page.visible:
		get_viewport().set_input_as_handled()
		_on_tray_pressed()
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()  # không cho sự kiện này đi tiếp
	if _confirm_page.visible:
		_on_back_pressed()
	elif _found_page.visible:
		_on_found_back_pressed()
	elif _disc_page.visible:
		_on_disc_cancel_pressed()
	else:
		Sfx.play("back")
		close()


# --- Trang chọn cách thêm ----------------------------------------------------------


func _on_find_pressed() -> void:
	Sfx.play("select")
	_found_return_page = Page.CHOICE
	_clear_results()
	_status_label.text = "Searching your shortcuts and game folders…"
	_detail_label.text = ""
	_show_found()
	GameFinder.search()


func _on_exe_pressed() -> void:
	_open_file_dialog(Page.CHOICE)


# Hộp thoại chọn file của Windows (use_native_dialog = true trong .tscn). Cần chuột.
func _open_file_dialog(return_page: Page) -> void:
	Sfx.play("select")
	_file_return_page = return_page
	_file_dialog.popup_centered()


func _on_file_selected(path: String) -> void:
	_show_confirm(path, default_title(path), [], "", _file_return_page)


func _on_disc_pressed() -> void:
	Sfx.play("select")
	_show_disc_step(DiscStep.READY if DiscWatcher.has_disc() else DiscStep.WAIT)


# --- Trang kết quả tìm kiếm ---------------------------------------------------------


func _on_search_finished(results: Array) -> void:
	if not visible or not _found_page.visible:
		return  # người dùng đã rời trang trong lúc chờ
	_found_results = results
	_clear_results()
	if results.is_empty():
		if _found_return_page == Page.DISC:
			_status_label.text = (
				"No new shortcuts were found. Some installers do not create one. "
				+ "Go back and choose the game's .exe file instead."
			)
		else:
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
	if _found_return_page == Page.DISC:
		_show_disc_step(DiscStep.INSTALLING)
	else:
		_show_choice(_find_button)


func _clear_results() -> void:
	for child: Node in _result_list.get_children():
		_result_list.remove_child(child)
		child.queue_free()


# --- Trang cài từ đĩa ---------------------------------------------------------------


# Hiện một bước của luồng cài từ đĩa: đặt chữ, bật/tắt nút phù hợp, đặt focus.
func _show_disc_step(step: DiscStep) -> void:
	_disc_step = step
	_heading.text = "Install from Disc"
	_show_page(Page.DISC)
	var has_disc: bool = DiscWatcher.has_disc()
	if has_disc:
		_disc_drive = DiscWatcher.first_disc()
	var setup: String = DiscWatcher.setup_path(_disc_drive) if has_disc else ""

	_run_setup_button.visible = step == DiscStep.READY and setup != ""
	_open_disc_button.visible = step != DiscStep.WAIT and has_disc
	_done_button.visible = step == DiscStep.INSTALLING
	_disc_exe_button.visible = step == DiscStep.INSTALLING
	_tray_button.visible = step != DiscStep.INSTALLING and not DiscWatcher.drives.is_empty()
	_tray_button.text = "Eject Disc" if has_disc else "Open Tray"

	match step:
		DiscStep.WAIT:
			_disc_status.text = "Please insert a game disc"
			if not DiscWatcher.is_ready:
				_disc_detail.text = "Looking for disc drives…"
			elif DiscWatcher.drives.is_empty():
				_disc_detail.text = (
					"No disc drive was found. You can also use a disc image: "
					+ "right-click an .iso file and choose Mount."
				)
			else:
				_disc_detail.text = (
					"Waiting for a disc in drive %s…" % ", ".join(DiscWatcher.drives)
				)
			_focus_first([_tray_button, _disc_cancel_button])
		DiscStep.READY:
			var label: String = DiscWatcher.disc_label(_disc_drive)
			_disc_status.text = "Disc detected: %s" % (label if label != "" else _disc_drive)
			if setup != "":
				_disc_detail.text = (
					"Drive %s   •   Installer found: %s" % [_disc_drive, setup.get_file()]
				)
			else:
				_disc_detail.text = (
					"Drive %s   •   No installer was found. " % _disc_drive
					+ "Open the disc and start the installer yourself."
				)
			_focus_first([_run_setup_button, _open_disc_button])
		DiscStep.INSTALLING:
			_disc_status.text = "Waiting for installation…"
			_disc_detail.text = (
				"Install the game with its own installer. When it has finished, "
				+ "come back here and choose Done Installing."
			)
			_focus_first([_done_button])


func _focus_first(buttons: Array) -> void:
	for button: Button in buttons:
		if button.visible:
			button.grab_focus()
			return
	_disc_cancel_button.grab_focus()


func _on_run_setup_pressed() -> void:
	var setup: String = DiscWatcher.setup_path(_disc_drive)
	if setup == "" or not FileAccess.file_exists(setup):
		Sfx.play("back")
		_disc_detail.text = "The installer could not be found on the disc."
		return
	Sfx.play("select")
	# shell_open đi qua Windows Shell nên bộ cài cần quyền Admin vẫn hiện được hộp thoại UAC.
	if OS.shell_open(setup) != OK:
		_disc_detail.text = "Could not start the installer. Try Open Disc instead."
		return
	_start_waiting_for_install()


func _on_open_disc_pressed() -> void:
	Sfx.play("select")
	if OS.shell_open(_disc_drive + "/") != OK:  # mở ổ đĩa trong Explorer
		_disc_detail.text = "Could not open drive %s." % _disc_drive
		return
	if _disc_step != DiscStep.INSTALLING:
		_start_waiting_for_install()


# Ghi lại mốc thời gian, chuyển sang bước chờ cài và thu nhỏ launcher để bộ cài hiện rõ.
func _start_waiting_for_install() -> void:
	_install_since = int(Time.get_unix_time_from_system()) - INSTALL_SINCE_MARGIN_SEC
	_show_disc_step(DiscStep.INSTALLING)
	get_window().mode = Window.MODE_MINIMIZED


func _on_done_installing_pressed() -> void:
	Sfx.play("select")
	_found_return_page = Page.DISC
	_clear_results()
	_status_label.text = "Looking for shortcuts created by the installer…"
	_detail_label.text = ""
	_show_found()
	GameFinder.search(_install_since)


func _on_tray_pressed() -> void:
	if DiscWatcher.eject(_disc_drive if DiscWatcher.has_disc() else ""):
		Sfx.play("select")
	else:
		Sfx.play("back")


func _on_disc_cancel_pressed() -> void:
	Sfx.play("back")
	_show_choice(_disc_button)


func _on_disc_inserted(_drive: String, _label: String) -> void:
	if not (visible and _disc_page.visible):
		return
	if _disc_step == DiscStep.WAIT:
		Sfx.play("notify")
		_show_disc_step(DiscStep.READY)
	elif _disc_step == DiscStep.INSTALLING:
		_refresh_installing_buttons()


func _on_disc_removed(_drive: String) -> void:
	if not (visible and _disc_page.visible):
		return
	if _disc_step == DiscStep.READY and not DiscWatcher.has_disc():
		_show_disc_step(DiscStep.WAIT)
	elif _disc_step == DiscStep.INSTALLING:
		_refresh_installing_buttons()


# Đang chờ cài mà đổi đĩa (ví dụ bộ cài đòi đĩa 2): vẫn ở bước chờ cài, chỉ bật/tắt "Open Disc".
func _refresh_installing_buttons() -> void:
	var had_focus: bool = _open_disc_button.has_focus()
	if DiscWatcher.has_disc():
		_disc_drive = DiscWatcher.first_disc()
	_open_disc_button.visible = DiscWatcher.has_disc()
	if had_focus and not _open_disc_button.visible:
		_done_button.grab_focus()  # nút đang chọn vừa bị ẩn: chuyển focus sang nút khác


func _on_drives_changed() -> void:
	if visible and _disc_page.visible and _disc_step == DiscStep.WAIT:
		_show_disc_step(DiscStep.WAIT)


# --- Trang xác nhận ----------------------------------------------------------------


func _on_back_pressed() -> void:
	Sfx.play("back")
	match _confirm_return_page:
		Page.FOUND:
			_show_found()
		Page.CHOICE:
			_show_choice(_exe_button)
		Page.DISC:
			_show_disc_step(DiscStep.INSTALLING)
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
