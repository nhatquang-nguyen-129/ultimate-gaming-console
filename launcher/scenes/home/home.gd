# Home — màn hình chính của launcher (CLAUDE.md mục 7.2).
#
# Bố cục (xem home.tscn):
#   HeroBack/HeroFront : ảnh bìa 1920×1080 của game đang chọn, phủ toàn màn hình
#                        (2 lớp chồng nhau để crossfade)
#   TopBar             : tên launcher + 2 tab (Library / Settings) + đĩa + đồng hồ
#   InfoBox            : tên game rất to, "Played…", nút Play / Options / ★
#   GameRow/Track      : hàng tile 16:9 ở cuối màn hình, tile đang chọn luôn nằm bên trái
#   PromptBar          : gợi ý nút ở đáy màn hình, CounterLabel: "3 / 12"
#   SettingsPanel      : nội dung tab Settings (thay cho InfoBox + GameRow khi ở tab này)
#   AddGameDialog, GameOptionsDialog, Toast: hộp thoại và thông báo
#
# Thứ tự tile ở tab Library: [+] Add a Game → game Favorite (ghim, có ★) → game khác theo Recent
# (xem Library.get_home_games). Game Favorite đổi vị trí được bằng kéo thả chuột,
# hoặc Options → Sort rồi ←/→ (chế độ Move, dùng được với tay cầm).
#
# Có 2 "vùng điều khiển" (zone) ở tab Library:
#   ROW     : chọn tự do: trái/phải (hoặc rê chuột) để chọn game.
#   ACTIONS : card đang chọn bị KHÓA: A / Enter / click card (hoặc bấm lên) để vào.
#             Trái/phải chọn nút Play / Options / ★, A = bấm nút. Rê chuột qua card khác
#             không làm lựa chọn trôi đi. B / Esc hoặc click sang card khác để thoát khóa.
#   Ô Add a Game không khóa: bấm A là mở hộp thoại thêm game ngay.
#
# Home không tự đọc file hay chạy game: nó gọi autoload (Library, Artwork, GameRunner)
# và lắng nghe signal của chúng.
#
# Ghi chú cho người quen Python:
# - _process(delta) được Godot gọi MỖI KHUNG HÌNH (~60 lần/giây), delta = số giây từ khung trước.
# - Ở đây ta "hỏi" trạng thái nút trong _process (polling) thay vì chờ sự kiện, để có
#   hiệu ứng giữ nút thì tự cuộn liên tục cho cả bàn phím lẫn gamepad.
# - Các nút Play/Options/★ đặt focus_mode = None: Home tự quản lý nút nào đang chọn (vẽ
#   vòng sáng ActionHighlight), để một lần bấm A không bị Godot và Home xử lý 2 lần.
extends Control

enum Zone { ROW, ACTIONS }

const GAME_TILE_SCENE: PackedScene = preload("res://scenes/components/game_tile.tscn")

# Kích thước tile 16:9 (pixel, theo khung chuẩn 1920×1080)
const TILE_SMALL: Vector2 = Vector2(262, 147)
const TILE_BIG: Vector2 = Vector2(412, 232)
const TILE_GAP: float = 22.0
const ROW_LEFT: float = 96.0  # tile đang chọn luôn nằm ở vị trí này

const SLIDE_TIME: float = 0.3
const HERO_FADE_TIME: float = 0.2  # giây crossfade ảnh nền khi đổi card
const REPEAT_DELAY: float = 0.35
const REPEAT_RATE: float = 0.09

const TABS: Array[Dictionary] = [
	{"id": "library", "title": "Library"},
	{"id": "settings", "title": "Settings"},
]
const ACCENT_COLORS: Array = [Color("#3dd6f5"), Color("#06202b")]
const NEUTRAL_COLORS: Array = [Color("#3a4a63"), Color("#0b0f17")]
# Nền khi chọn ô Add a Game: cùng màu nền tối của màn hình Boot (scenes/boot/boot.tscn),
# kèm nền sóng (WaveBackground, shader assets/shaders/waves.gdshader) và logo + chữ RetroDisc
# (AddHero), giống màn hình Boot.
const INTRO_COLORS: Array = [Color(0.043, 0.059, 0.09), Color(0.043, 0.059, 0.09)]

var _tab_index: int = 0
var _zone: Zone = Zone.ROW
var _items: Array[Dictionary] = []  # dữ liệu các tile trên hàng
var _tiles: Array[GameTile] = []
var _index: int = 0  # tile đang chọn
var _action_index: int = 0  # nút đang chọn trong vùng ACTIONS
# Chế độ Move: đang đổi vị trí một game Favorite bằng ←/→ (A = lưu, B = hủy).
var _moving: bool = false
var _fallback_heroes: Dictionary = {}  # id -> ảnh nền dải màu (cache)
var _shown_hero_key: String = ""

var _held_dir: Vector2i = Vector2i.ZERO
var _repeat_timer: float = 0.0
var _row_tween: Tween
var _hero_tween: Tween
var _add_hero_tween: Tween
# Bỏ qua input tới hết khung hình này (tránh một lần bấm bị xử lý 2 lần khi vừa đóng dialog).
var _ignore_input_until_frame: int = -1

@onready var _hero_back: TextureRect = $HeroBack
@onready var _hero_front: TextureRect = $HeroFront
@onready var _add_hero: VBoxContainer = $AddHero
@onready var _wave_background: ColorRect = $WaveBackground
@onready var _tab_buttons: Array[Button] = [$TopBar/Tabs/LibraryTab, $TopBar/Tabs/SettingsTab]
@onready var _clock_label: Label = $TopBar/ClockLabel
@onready var _disc_label: Label = $TopBar/DiscLabel
@onready var _title_label: Label = $InfoBox/TitleLabel
@onready var _played_label: Label = $InfoBox/PlayedLabel
@onready var _play_button: Button = $InfoBox/Actions/PlayButton
@onready var _options_button: Button = $InfoBox/Actions/OptionsButton
@onready var _favorite_button: Button = $InfoBox/Actions/FavoriteButton
@onready var _action_highlight: Panel = $ActionHighlight
@onready var _game_track: Control = $GameRow/Track
# Hàng gợi ý nút ở đáy màn hình. Các biểu tượng nút (và LB/RB cạnh thanh tab) TỰ ĐỔI
# khi người dùng chuyển giữa chuột/phím và gamepad, xem button_glyph.gd.
@onready var _prompt_bar: PromptBar = $PromptBar
@onready var _counter_label: Label = $CounterLabel
@onready var _info_box: VBoxContainer = $InfoBox
@onready var _game_row: Control = $GameRow
@onready var _settings_panel: SettingsPanel = $SettingsPanel
@onready var _toast: Toast = $Toast
@onready var _add_dialog: AddGameDialog = $AddGameDialog
@onready var _options_dialog: GameOptionsDialog = $GameOptionsDialog
@onready var _game_overlay: GameOverlay = $GameOverlay
@onready var _clock_timer: Timer = $ClockTimer


func _ready() -> void:
	# Nối signal với hàm xử lý (giống đăng ký callback).
	for i in _tab_buttons.size():
		_tab_buttons[i].pressed.connect(_select_tab.bind(i))  # bind: gắn sẵn tham số i
	_play_button.pressed.connect(_press_action.bind(_play_button))
	_options_button.pressed.connect(_press_action.bind(_options_button))
	_favorite_button.pressed.connect(_press_action.bind(_favorite_button))
	for button: Button in [_play_button, _options_button, _favorite_button]:
		button.mouse_entered.connect(_on_action_hovered.bind(button))

	_clock_timer.timeout.connect(_update_clock)
	InputMode.input_mode_changed.connect(_on_input_mode_changed)
	Library.library_changed.connect(_on_library_changed)
	Artwork.art_loaded.connect(_on_art_loaded)
	Artwork.cover_changed.connect(_on_cover_changed)
	Artwork.cover_failed.connect(
		func(_id: String, message: String) -> void: _toast.show_message(message)
	)
	GameRunner.game_exited.connect(_on_game_exited)
	GameRunner.launch_failed.connect(_on_launch_failed)
	GameRunner.home_requested.connect(_on_home_requested)
	_game_overlay.closed.connect(_on_dialog_closed)
	DiscWatcher.disc_inserted.connect(_on_disc_inserted)
	DiscWatcher.disc_removed.connect(func(_drive: String) -> void: _update_disc_indicator())
	DiscWatcher.drives_changed.connect(_update_disc_indicator)
	_add_dialog.game_added.connect(_on_game_added)
	_add_dialog.closed.connect(_on_dialog_closed)
	_options_dialog.closed.connect(_on_dialog_closed)
	_options_dialog.move_requested.connect(_start_move)
	_settings_panel.message_requested.connect(func(text: String) -> void: _toast.show_message(text))
	_options_dialog.game_renamed.connect(
		func(title: String) -> void: _toast.show_message("Renamed to %s" % title)
	)
	_options_dialog.game_removed.connect(
		func(title: String) -> void: _toast.show_message("Removed %s from your library" % title)
	)
	# Kéo thả file từ Explorer vào cửa sổ launcher.
	get_window().files_dropped.connect(_on_files_dropped)

	_update_clock()
	_update_tab_visuals()
	_rebuild("", 0)  # mở launcher: chọn sẵn ô Add a Game (đầu hàng)

	# Báo lỗi đọc file cấu hình (nếu có) thay vì im lặng.
	for error: String in [Settings.last_error, Library.last_error]:
		if error != "":
			_toast.show_message(error)


func _process(delta: float) -> void:
	if not _can_handle_input():
		_held_dir = Vector2i.ZERO
		return
	if _is_settings_tab():
		_process_settings_tab()
		return
	if _moving:
		_process_move_mode()
		return
	_handle_direction(delta)

	if Input.is_action_just_pressed("ui_accept"):
		if _zone == Zone.ACTIONS:
			_press_action(_visible_actions()[_action_index])
		else:
			_select_current()
	elif Input.is_action_just_pressed("ui_cancel"):
		_go_back()
	elif Input.is_action_just_pressed("options"):
		_open_options()
	elif Input.is_action_just_pressed("favorite"):
		_toggle_favorite()
	elif Input.is_action_just_pressed("tab_prev"):
		_select_tab(_tab_index - 1)
	elif Input.is_action_just_pressed("tab_next"):
		_select_tab(_tab_index + 1)
	elif Input.is_action_just_pressed("eject"):
		_eject_disc()


# Home chỉ nhận điều khiển khi không có dialog, không có game đang chạy / đang khởi chạy.
func _can_handle_input() -> bool:
	return (
		not _add_dialog.visible
		and not _options_dialog.visible
		and not GameRunner.is_game_running
		and not GameRunner.is_launching
		and Engine.get_process_frames() > _ignore_input_until_frame
	)


# Ở tab Settings: các mục là Button, Godot tự xử lý lên/xuống/A (hệ thống focus).
# Home chỉ lo chuyển tab, Back (về tab Library) và mở khay đĩa.
func _process_settings_tab() -> void:
	if Input.is_action_just_pressed("tab_prev"):
		_select_tab(_tab_index - 1)
	elif Input.is_action_just_pressed("tab_next"):
		_select_tab(_tab_index + 1)
	elif Input.is_action_just_pressed("ui_cancel"):
		Sfx.play("back")
		_select_tab(0)
	elif Input.is_action_just_pressed("eject"):
		_eject_disc()


func _is_settings_tab() -> bool:
	return TABS[_tab_index]["id"] == "settings"


# --- Dựng hàng game ---------------------------------------------------------------


# select_id: id muốn chọn sau khi dựng. Không tìm thấy thì chọn vị trí fallback_index.
func _rebuild(select_id: String, fallback_index: int) -> void:
	for tile: GameTile in _tiles:
		_game_track.remove_child(tile)
		tile.queue_free()  # xóa node (giống del, nhưng Godot xóa an toàn ở cuối khung hình)
	_tiles.clear()
	_items.clear()
	_moving = false

	_items.append({"kind": "add", "id": "_add", "title": "Add a Game", "colors": ACCENT_COLORS})
	for game: Dictionary in Library.get_home_games():
		var item: Dictionary = {
			"kind": "game",
			"id": game["id"],
			"title": game["title"],
			"colors": Artwork.colors_for(game["id"]),
			"favorite": game.get("favorite", false),
		}
		_items.append(item)

	for i in _items.size():
		var item: Dictionary = _items[i]
		var tile: GameTile = GAME_TILE_SCENE.instantiate()
		_game_track.add_child(tile)  # add_child TRƯỚC, setup SAU (xem game_tile.gd)
		tile.setup(item, i, Artwork.make_gradient(item["colors"], false))
		tile.hovered.connect(_on_tile_hovered)
		tile.clicked.connect(_on_tile_clicked)
		tile.options_requested.connect(_on_tile_options_requested)
		tile.wheel_scrolled.connect(_on_tile_wheel_scrolled)
		tile.favorite_dropped.connect(_on_favorite_dropped)
		_tiles.append(tile)
		if item["kind"] == "game":
			_apply_thumb(tile)

	_index = clampi(fallback_index, 0, maxi(0, _items.size() - 1))
	for i in _items.size():
		if _items[i]["id"] == select_id:
			_index = i
	if _visible_actions().is_empty():
		_zone = Zone.ROW
	_refresh(false)


func _apply_thumb(tile: GameTile) -> void:
	var game_id: String = tile.data["id"]
	if Artwork.has_cached(game_id, "thumb"):
		var thumb: Texture2D = Artwork.get_cached(game_id, "thumb")
		if thumb != null:
			tile.set_cover(thumb)
	else:
		Artwork.request(game_id, "thumb")  # nạp ở nền, xong sẽ gọi _on_art_loaded


# --- Điều hướng ------------------------------------------------------------------


func _handle_direction(delta: float) -> void:
	var dir := Vector2i.ZERO
	if Input.is_action_pressed("ui_left"):
		dir.x -= 1
	if Input.is_action_pressed("ui_right"):
		dir.x += 1
	if Input.is_action_pressed("ui_up"):
		dir.y -= 1
	if Input.is_action_pressed("ui_down"):
		dir.y += 1

	if dir != _held_dir:
		# Vừa bấm hướng mới (hoặc vừa thả): đi một bước ngay, rồi chờ để lặp.
		_held_dir = dir
		_repeat_timer = REPEAT_DELAY
		if dir != Vector2i.ZERO:
			_navigate(dir)
	elif dir != Vector2i.ZERO:
		# Đang giữ nút: hết thời gian chờ thì đi tiếp một bước.
		_repeat_timer -= delta
		if _repeat_timer <= 0.0:
			_repeat_timer = REPEAT_RATE
			_navigate(dir)


func _navigate(dir: Vector2i) -> void:
	if dir.x != 0:
		if _zone == Zone.ROW:
			_select_index(_index + dir.x)
		else:
			_select_action(_action_index + dir.x)
	elif dir.y < 0 and _zone == Zone.ROW and not _visible_actions().is_empty():
		_zone = Zone.ACTIONS
		_action_index = 0
		Sfx.play("move")
		_refresh(true)
	elif dir.y > 0 and _zone == Zone.ACTIONS:
		_zone = Zone.ROW
		Sfx.play("move")
		_refresh(true)


func _select_index(new_index: int) -> void:
	if _items.is_empty():
		return
	new_index = clampi(new_index, 0, _items.size() - 1)
	if new_index == _index and _zone == Zone.ROW:
		return
	_index = new_index
	_zone = Zone.ROW
	Sfx.play("move")
	_refresh(true)


func _select_action(new_index: int) -> void:
	var actions: Array[Button] = _visible_actions()
	new_index = clampi(new_index, 0, actions.size() - 1)
	if new_index == _action_index:
		return
	_action_index = new_index
	Sfx.play("move")
	_update_prompts()
	_update_action_highlight()


func _select_tab(new_tab: int) -> void:
	new_tab = posmod(new_tab, TABS.size())  # vòng tròn: từ tab cuối sang tab đầu
	if new_tab == _tab_index:
		return
	if _moving:
		_cancel_move()
	_tab_index = new_tab
	_zone = Zone.ROW
	Sfx.play("move")
	_update_tab_visuals()
	_apply_tab_view()


# Tab Library: hiện InfoBox + hàng tile. Tab Settings: hiện SettingsPanel thay vào chỗ đó.
func _apply_tab_view() -> void:
	var settings: bool = _is_settings_tab()
	_info_box.visible = not settings
	_game_row.visible = not settings
	_counter_label.visible = not settings
	_settings_panel.visible = settings
	if settings:
		_settings_panel.open()  # đặt focus vào mục đầu tiên
	else:
		get_viewport().gui_release_focus()  # bỏ focus khỏi các nút của Settings
	_refresh(false)


# --- Hành động -------------------------------------------------------------------


# A / Enter / click trên card đang chọn: card game thì khóa card (vào hàng nút, chọn sẵn Play),
# ô Add a Game thì mở hộp thoại thêm game.
func _select_current() -> void:
	var item: Dictionary = _current_item()
	if item.is_empty():
		return
	Sfx.play("select")
	if item["kind"] == "add":
		_add_dialog.open()
	else:
		_zone = Zone.ACTIONS
		_action_index = 0  # nút Play
		_refresh(true)


func _press_action(button: Button) -> void:
	if not _can_handle_input():
		return
	if button == _play_button:
		var item: Dictionary = _current_item()
		if item.get("kind") == "game":
			_launch_game(item["id"])
	elif button == _options_button:
		_open_options()
	elif button == _favorite_button:
		_toggle_favorite()


func _launch_game(game_id: String) -> void:
	var game: Dictionary = Library.find_game(game_id)
	if game.is_empty():
		return
	Sfx.play("select")
	_toast.show_message("Starting %s…" % game["title"])
	GameRunner.launch(game)


func _go_back() -> void:
	# Back ở hàng nút: xuống lại hàng game. Ở hàng game: về game đầu tiên (sau ô Add a Game).
	var first_game: int = 1 if _items.size() > 1 else 0
	if _zone == Zone.ACTIONS:
		_zone = Zone.ROW
	elif _index != first_game:
		_index = first_game
	else:
		return
	Sfx.play("back")
	_refresh(true)


func _open_options() -> void:
	var item: Dictionary = _current_item()
	if item.get("kind") != "game":
		return
	var game: Dictionary = Library.find_game(item["id"])
	if game.is_empty():
		return
	Sfx.play("select")
	_options_dialog.open(game)


func _toggle_favorite() -> void:
	var item: Dictionary = _current_item()
	if item.get("kind") != "game":
		return
	var game: Dictionary = Library.find_game(item["id"])
	var favorite: bool = not game.get("favorite", false)
	if not Library.set_favorite(item["id"], favorite):
		_toast.show_message(Library.last_error)
		return
	Sfx.play("select")
	if favorite:
		_toast.show_message("Added %s to Favorites" % game["title"])
	else:
		_toast.show_message("Removed %s from Favorites" % game["title"])


# --- Đổi vị trí game Favorite --------------------------------------------------------


# Số game Favorite: chúng nằm liền nhau ở vị trí 1..count (ngay sau ô Add a Game).
func _favorite_count() -> int:
	var count: int = 0
	for item: Dictionary in _items:
		if item.get("favorite", false):
			count += 1
	return count


# Danh sách id các game Favorite theo thứ tự đang hiển thị.
func _favorite_ids() -> Array[String]:
	var ids: Array[String] = []
	for item: Dictionary in _items:
		if item.get("favorite", false):
			ids.append(item["id"])
	return ids


# Vào chế độ Move cho một game Favorite (từ Options → Sort).
func _start_move(game_id: String) -> void:
	for i in _items.size():
		if _items[i]["id"] == game_id and _items[i].get("favorite", false):
			_index = i
			_zone = Zone.ROW
			_moving = true
	if not _moving:
		return
	for tile: GameTile in _tiles:
		tile.drag_enabled = false
		tile.set_moving(tile.index == _index)
	_refresh(true)


func _process_move_mode() -> void:
	if Input.is_action_just_pressed("ui_left"):
		_move_step(-1)
	elif Input.is_action_just_pressed("ui_right"):
		_move_step(1)
	elif Input.is_action_just_pressed("ui_accept"):
		_commit_move()
	elif Input.is_action_just_pressed("ui_cancel"):
		Sfx.play("back")
		_cancel_move()


# Đổi chỗ game đang di chuyển với game Favorite bên cạnh (không ra khỏi nhóm Favorite).
func _move_step(direction: int) -> void:
	var target: int = _index + direction
	if target < 1 or target > _favorite_count():
		return
	var item: Dictionary = _items[_index]
	_items[_index] = _items[target]
	_items[target] = item
	var tile: GameTile = _tiles[_index]
	_tiles[_index] = _tiles[target]
	_tiles[target] = tile
	_tiles[_index].index = _index
	_tiles[target].index = target
	_index = target
	Sfx.play("move")
	_refresh(true)


func _commit_move() -> void:
	_moving = false
	if not Library.set_favorite_order(_favorite_ids()):
		_toast.show_message(Library.last_error)
		_rebuild(_current_id(), _index)
		return
	Sfx.play("select")
	_toast.show_message("Favorites order saved")  # Library phát library_changed → dựng lại hàng


func _cancel_move() -> void:
	_moving = false
	_rebuild(_current_id(), _index)  # dựng lại theo thứ tự đã lưu trong Library


# Kéo một tile Favorite (source_id) và thả lên tile Favorite khác: chèn vào vị trí đó.
func _on_favorite_dropped(source_id: String, target: GameTile) -> void:
	if not _can_handle_input() or _moving:
		return
	var ids: Array[String] = _favorite_ids()
	var target_position: int = ids.find(str(target.data["id"]))
	if not ids.has(source_id) or target_position == -1:
		return
	ids.erase(source_id)
	ids.insert(target_position, source_id)
	if not Library.set_favorite_order(ids):
		_toast.show_message(Library.last_error)
		return
	Sfx.play("select")


# --- Cập nhật hiển thị -----------------------------------------------------------


func _refresh(animate: bool) -> void:
	_layout_row(animate)
	_update_info()
	_update_hero(animate)
	_update_add_hero(animate)
	_update_prompts()
	# Chờ Godot xếp lại vị trí các nút (vì chữ trên nút có thể vừa đổi) rồi mới đặt vòng sáng.
	_update_action_highlight.call_deferred()


# Tile đang chọn to hơn và luôn nằm ở ROW_LEFT; các tile khác nhỏ, canh giữa theo chiều dọc.
# Tile phía trước tile đang chọn trượt ra ngoài mép trái màn hình (như ảnh mẫu).
func _layout_row(animate: bool) -> void:
	if _row_tween:
		_row_tween.kill()
	if animate:
		# set_parallel(true): mọi tween_property bên dưới chạy CÙNG LÚC thay vì lần lượt.
		_row_tween = create_tween().set_parallel(true)
		_row_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	var x: float = 0.0
	var selected_x: float = 0.0
	for tile: GameTile in _tiles:
		var is_current: bool = tile.index == _index
		var tile_size: Vector2 = TILE_BIG if is_current else TILE_SMALL
		if is_current:
			selected_x = x
		var target_pos := Vector2(x, (TILE_BIG.y - tile_size.y) / 2.0)
		if animate:
			_row_tween.tween_property(tile, "position", target_pos, SLIDE_TIME)
			_row_tween.tween_property(tile, "size", tile_size, SLIDE_TIME)
		else:
			tile.position = target_pos
			tile.size = tile_size
		tile.set_selected(is_current)
		x += tile_size.x + TILE_GAP

	var track_x: float = ROW_LEFT - selected_x
	if animate:
		_row_tween.tween_property(_game_track, "position:x", track_x, SLIDE_TIME)
	else:
		_game_track.position.x = track_x


func _update_info() -> void:
	var item: Dictionary = _current_item()
	var kind: String = item.get("kind", "")

	if kind == "game":
		var game: Dictionary = Library.find_game(item["id"])
		_title_label.text = game["title"]
		var played: String = _last_played_text(game.get("last_played"))
		var play_time: int = int(game.get("play_time", 0))
		if play_time > 0:
			played += "   ·   %s in total" % _duration_text(play_time)
		_played_label.text = played
		_favorite_button.text = "★" if game.get("favorite", false) else "☆"
	else:
		# Ô Add a Game: không hiện chữ (tên đã có trên tile và trong gợi ý nút).
		_title_label.text = ""
		_played_label.text = ""

	var actions: Array[Button] = _visible_actions()
	_play_button.visible = actions.has(_play_button)
	_options_button.visible = actions.has(_options_button)
	_favorite_button.visible = actions.has(_favorite_button)
	_action_index = clampi(_action_index, 0, maxi(0, actions.size() - 1))

	var game_count: int = 0
	for entry: Dictionary in _items:
		if entry["kind"] == "game":
			game_count += 1
	# Ô Add a Game ở vị trí 0, nên game thứ nhất có _index = 1.
	_counter_label.text = "%d / %d" % [_index, game_count] if kind == "game" else ""


# Các nút đang hiện ở vùng ACTIONS, theo loại tile đang chọn.
func _visible_actions() -> Array[Button]:
	match _current_item().get("kind", ""):
		"game":
			return [_play_button, _options_button, _favorite_button]
	return []  # ô Add a Game không có nút: bấm A trên ô là mở hộp thoại


func _update_action_highlight() -> void:
	var actions: Array[Button] = _visible_actions()
	if _zone != Zone.ACTIONS or actions.is_empty() or _is_settings_tab():
		_action_highlight.visible = false
		return
	var button: Button = actions[clampi(_action_index, 0, actions.size() - 1)]
	_action_highlight.visible = true
	_action_highlight.position = button.global_position - global_position - Vector2(7, 7)
	_action_highlight.size = button.size + Vector2(14, 14)


# Nền sóng + logo + chữ RetroDisc: hiện mờ dần khi chọn ô Add a Game (ở tab Library),
# ẩn khi chọn game khác. Ẩn hẳn (visible = false) khi không dùng để card đồ họa khỏi vẽ sóng.
func _update_add_hero(animate: bool) -> void:
	var show: bool = not _is_settings_tab() and _current_item().get("kind") == "add"
	var target_alpha: float = 1.0 if show else 0.0
	if is_equal_approx(_add_hero.modulate.a, target_alpha):
		return
	if _add_hero_tween:
		_add_hero_tween.kill()
	if show:
		_wave_background.visible = true
	if not animate:
		_set_add_hero_alpha(target_alpha)
		return
	_add_hero_tween = create_tween().set_trans(Tween.TRANS_SINE)
	# tween_method gọi hàm _set_add_hero_alpha với giá trị chạy dần từ alpha hiện tại tới đích.
	_add_hero_tween.tween_method(
		_set_add_hero_alpha, _add_hero.modulate.a, target_alpha, HERO_FADE_TIME
	)


func _set_add_hero_alpha(alpha: float) -> void:
	_add_hero.modulate.a = alpha
	_wave_background.modulate.a = alpha
	_wave_background.visible = alpha > 0.0


# Ảnh nền: bản lớn của ảnh bìa > bản nhỏ (tạm, trong lúc chờ bản lớn) > dải màu tự sinh.
func _update_hero(animate: bool) -> void:
	var item: Dictionary = _current_item()
	if _is_settings_tab():
		item = {"id": "_settings", "colors": NEUTRAL_COLORS}  # nền dải màu trung tính
	elif item.get("kind") == "add":
		item = {"id": "_add", "colors": INTRO_COLORS}  # tile vẫn xanh, chỉ đổi nền
	var id: String = item.get("id", "_empty")
	var texture: Texture2D = null
	var key: String = id + "/fallback"

	if item.get("kind") == "game":
		if Artwork.has_cached(id, "full") and Artwork.get_cached(id, "full") != null:
			texture = Artwork.get_cached(id, "full")
			key = id + "/full"
		else:
			Artwork.request(id, "full")  # nạp xong sẽ gọi _on_art_loaded và chuyển ảnh lại
			if Artwork.has_cached(id, "thumb") and Artwork.get_cached(id, "thumb") != null:
				texture = Artwork.get_cached(id, "thumb")
				key = id + "/thumb"

	if texture == null:
		if not _fallback_heroes.has(id):
			var colors: Array = item.get("colors", NEUTRAL_COLORS)
			_fallback_heroes[id] = Artwork.make_gradient(colors, true)
		texture = _fallback_heroes[id]

	if key == _shown_hero_key:
		return
	_shown_hero_key = key
	if _hero_tween:
		_hero_tween.kill()
	_hero_back.texture = _hero_front.texture
	_hero_front.texture = texture
	if animate:
		_hero_front.modulate.a = 0.0
		_hero_tween = create_tween().set_trans(Tween.TRANS_SINE)
		_hero_tween.tween_property(_hero_front, "modulate:a", 1.0, HERO_FADE_TIME)
	else:
		_hero_front.modulate.a = 1.0


func _update_tab_visuals() -> void:
	for i in _tab_buttons.size():
		var selected: bool = i == _tab_index
		var color := Color(1, 1, 1, 1.0 if selected else 0.55)
		_tab_buttons[i].add_theme_color_override("font_color", color)
		_tab_buttons[i].get_node("Underline").visible = selected


# Biểu tượng đĩa trên TopBar: hiện tên đĩa khi có đĩa trong ổ.
func _update_disc_indicator() -> void:
	var drive: String = DiscWatcher.first_disc()
	_disc_label.visible = drive != ""
	if drive != "":
		var label: String = DiscWatcher.disc_label(drive)
		_disc_label.text = "DISC   %s" % (label if label != "" else drive)
	_update_prompts()


func _eject_disc() -> void:
	if DiscWatcher.eject():
		Sfx.play("select")
		_toast.show_message("Opening the disc tray…")
	else:
		Sfx.play("back")
		_toast.show_message("No disc drive was found")


func _update_clock() -> void:
	var now: Dictionary = Time.get_time_dict_from_system()
	_clock_label.text = "%02d:%02d" % [now["hour"], now["minute"]]


# Chọn các gợi ý phù hợp với thứ đang chọn. PromptBar chỉ dựng lại khi danh sách thật sự đổi.
func _update_prompts() -> void:
	var kind: String = _current_item().get("kind", "")
	var prompts: Array = []
	if _moving:
		prompts.append([["ui_left", "ui_right"], "Move"])
		prompts.append(["ui_accept", "Done"])
		prompts.append(["ui_cancel", "Cancel"])
		_prompt_bar.set_prompts(prompts)
		return
	if _is_settings_tab():
		prompts.append(["ui_accept", "Select"])
		prompts.append(["ui_cancel", "Back"])
	elif _zone == Zone.ACTIONS:
		# Card đang khóa: gợi ý A ghi đúng tên nút đang chọn.
		var actions: Array[Button] = _visible_actions()
		var names: Array[String] = ["Play", "Options", "Favorite"]
		var action_name: String = "Select"
		if _action_index < actions.size():
			action_name = names[[_play_button, _options_button, _favorite_button].find(
				actions[_action_index]
			)]
		prompts.append(["ui_accept", action_name])
		prompts.append([["ui_left", "ui_right"], "Choose"])
		prompts.append(["ui_cancel", "Back"])
	elif kind == "game":
		prompts.append(["ui_accept", "Select"])
		prompts.append(["options", "Options"])
		prompts.append(["favorite", "Favorite"])
	elif kind == "add":
		prompts.append(["ui_accept", "Add a Game"])
	prompts.append([["tab_prev", "tab_next"], "Tabs"])
	if DiscWatcher.has_disc():
		prompts.append(["eject", "Eject"])
	_prompt_bar.set_prompts(prompts)


# "Played today" / "Played yesterday" / "Played 5 days ago" / "Never played"
func _last_played_text(last_played: Variant) -> String:
	if last_played == null or str(last_played) == "":
		return "Never played"
	# Cả hai mốc đều là giờ địa phương dạng chuỗi ISO, đổi ra số giây để trừ nhau.
	var played: int = Time.get_unix_time_from_datetime_string(str(last_played))
	var today: int = Time.get_unix_time_from_datetime_string(Time.get_date_string_from_system())
	if played >= today:
		return "Played today"
	var days: int = int(ceil(float(today - played) / 86400.0))
	if days <= 1:
		return "Played yesterday"
	return "Played %d days ago" % days


# 45 -> "less than a minute", 600 -> "10 min", 5400 -> "1 h 30 min"
func _duration_text(seconds: int) -> String:
	var minutes: int = seconds / 60
	if minutes < 1:
		return "less than a minute"
	if minutes < 60:
		return "%d min" % minutes
	return "%d h %d min" % [minutes / 60, minutes % 60]


func _current_item() -> Dictionary:
	if _index >= 0 and _index < _items.size():
		return _items[_index]
	return {}


func _current_id() -> String:
	return str(_current_item().get("id", ""))


# --- Xử lý signal từ autoload / dialog -----------------------------------------------


func _on_input_mode_changed(_mode: int) -> void:
	_update_prompts()
	_update_info()


func _on_library_changed() -> void:
	_rebuild(_current_id(), _index)


func _on_art_loaded(game_id: String, size: String, texture: Texture2D) -> void:
	if size == "thumb":
		for tile: GameTile in _tiles:
			if tile.data.get("id") == game_id:
				tile.set_cover(texture)
	if game_id == _current_id():
		_update_hero(true)


# Ảnh bìa của một game vừa đổi: dựng lại hàng tile (nạp lại ảnh) và vẽ lại ảnh nền.
func _on_cover_changed(_game_id: String, message: String) -> void:
	_shown_hero_key = ""  # bắt buộc vẽ lại ảnh nền dù khóa "id/full" trùng với ảnh cũ
	_rebuild(_current_id(), _index)
	_toast.show_message(message)


func _on_disc_inserted(drive: String, label: String) -> void:
	_update_disc_indicator()
	# Đang mở dialog (ví dụ đang ở trang cài từ đĩa) thì dialog tự xử lý, Home không báo thêm.
	if _add_dialog.visible or _options_dialog.visible or GameRunner.is_game_running:
		return
	# Toast tự phát âm báo, không cần gọi Sfx ở đây.
	var disc_name: String = label if label != "" else drive
	_toast.show_message("Disc detected: %s   •   Open Add Game to install it" % disc_name)


func _on_game_exited(_game_id: String) -> void:
	# Bỏ qua phím còn đọng lại từ lúc chơi game (ví dụ nút A vừa bấm để thoát game).
	_ignore_input_until_frame = Engine.get_process_frames() + 10


# Người dùng giữ Select + Start khi đang chơi: launcher đã hiện lại, hỏi Resume / Close.
func _on_home_requested(game_id: String) -> void:
	var game: Dictionary = Library.find_game(game_id)
	_game_overlay.open(str(game.get("title", "The game")))


func _on_launch_failed(_game_id: String, message: String) -> void:
	_toast.show_message(message)


func _on_game_added(entry: Dictionary) -> void:
	# Chuyển về tab Library (nếu đang ở Settings) và chọn game vừa thêm.
	_zone = Zone.ROW
	if _is_settings_tab():
		_tab_index = 0
		_update_tab_visuals()
		_apply_tab_view()
	_rebuild(entry["id"], 1)
	_toast.show_message("Added %s to your library" % entry["title"])


func _on_dialog_closed() -> void:
	_ignore_input_until_frame = Engine.get_process_frames()


func _on_files_dropped(files: PackedStringArray) -> void:
	if GameRunner.is_game_running or GameRunner.is_launching:
		return
	for path: String in files:
		if path.get_extension().to_lower() == "exe":
			_add_dialog.open_with_exe(path)
			return
		if Artwork.is_image_file(path):
			_drop_artwork(path)
			return
	_toast.show_message("Drop an .exe file to add a game, or an image to set the artwork")


# --- Xử lý chuột --------------------------------------------------------------------


func _on_tile_hovered(tile: GameTile) -> void:
	# Chỉ nhận hover khi chuột thật sự di chuyển (xem InputMode.mouse_recently_moved),
	# và không nhận khi đang kéo thả (nếu không, hàng tile sẽ trượt đi dưới con trỏ).
	# Card đang bị khóa (vùng ACTIONS) thì cũng không đổi lựa chọn theo chuột.
	if _moving or _zone == Zone.ACTIONS or get_viewport().gui_is_dragging():
		return
	if _can_handle_input() and InputMode.mouse_recently_moved():
		_select_index(tile.index)


func _on_tile_clicked(tile: GameTile) -> void:
	if not _can_handle_input() or _moving:
		return
	# Click card đang chọn = khóa card (hoặc mở hộp thoại nếu là ô Add a Game).
	# Click card khác = thoát khóa và chọn card đó (_select_index đưa về vùng ROW).
	if tile.index == _index:
		if _zone == Zone.ROW:
			_select_current()
	else:
		_select_index(tile.index)


func _on_tile_options_requested(tile: GameTile) -> void:
	if _can_handle_input() and not _moving:
		_select_index(tile.index)
		_open_options()


func _on_tile_wheel_scrolled(_tile: GameTile, direction: int) -> void:
	if _can_handle_input() and not _moving and _zone == Zone.ROW:
		_select_index(_index + direction)


func _on_action_hovered(button: Button) -> void:
	if not _can_handle_input() or _moving or not InputMode.mouse_recently_moved():
		return
	# Chỉ đổi nút được chọn khi card đã khóa; rê chuột qua nút lúc chưa khóa thì không khóa card.
	# (Click thẳng vào nút vẫn bấm được ở cả hai vùng.)
	var actions: Array[Button] = _visible_actions()
	var new_index: int = actions.find(button)
	if new_index == -1 or _zone != Zone.ACTIONS:
		return
	if new_index != _action_index:
		_action_index = new_index
		_update_prompts()
		_update_action_highlight()


# Kéo thả ảnh vào cửa sổ: đặt làm ảnh bìa cho game đang chọn.
func _drop_artwork(path: String) -> void:
	if _add_dialog.visible:
		return
	var item: Dictionary = _current_item()
	if item.get("kind") != "game":
		_toast.show_message("Select a game first, then drop the image on the window")
		return
	_toast.show_message("Updating artwork for %s…" % item["title"])
	Artwork.set_cover_from_file(item["id"], path)
