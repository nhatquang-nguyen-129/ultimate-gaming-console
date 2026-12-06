# Home — màn hình chính của launcher (CLAUDE.md mục 7.2).
#
# Bố cục (xem home.tscn):
#   HeroBack/HeroFront : 2 lớp ảnh nền lớn, chồng nhau để làm hiệu ứng chuyển mờ (crossfade)
#   TopBar             : tên launcher + đồng hồ
#   InfoBox            : tên + thông tin của mục đang chọn
#   GameRow/Track      : hàng tile game (ô đầu là "Library"), lấy từ autoload Library
#   CardRow/Track      : hàng thẻ lớn ("Recently Played", "Add Game"...)
#   AddGameDialog      : hộp thoại thêm game (ẩn cho tới khi chọn card "Add Game")
#   GameOptionsDialog  : menu tùy chọn của game: Play / Rename / Remove from Library
#
# Home không tự đọc file hay chạy game: nó gọi autoload (Library, Artwork, GameRunner)
# và lắng nghe signal của chúng.
#
# Ghi chú cho người quen Python:
# - _process(delta) được Godot gọi MỖI KHUNG HÌNH (~60 lần/giây), delta = số giây từ khung trước.
# - Ở đây ta "hỏi" trạng thái nút trong _process (polling) thay vì chờ sự kiện, để có
#   hiệu ứng giữ nút thì tự cuộn liên tục cho cả bàn phím lẫn gamepad.
extends Control

const GAME_TILE_SCENE: PackedScene = preload("res://scenes/components/game_tile.tscn")
const HOME_CARD_SCENE: PackedScene = preload("res://scenes/components/home_card.tscn")

# Kích thước hàng tile (pixel, theo khung chuẩn 1920×1080)
const TILE_SMALL: float = 190.0
const TILE_BIG: float = 280.0
const TILE_GAP: float = 16.0
const ROW_LEFT: float = 80.0  # lề trái của hàng
const CARD_SIZE: Vector2 = Vector2(320, 160)
const CARD_GAP: float = 24.0

const SLIDE_TIME: float = 0.28  # thời gian trượt hàng tile
const HERO_FADE_TIME: float = 0.4  # thời gian chuyển ảnh nền

# Giữ nút hướng: chờ REPEAT_DELAY giây rồi tự lặp mỗi REPEAT_RATE giây.
const REPEAT_DELAY: float = 0.35
const REPEAT_RATE: float = 0.09

const LIBRARY_ITEM_ID: String = "_library"

enum Row { GAMES, CARDS }

var _row: Row = Row.GAMES
var _game_index: int = 0
var _card_index: int = 0

var _game_items: Array[Dictionary] = []
var _card_items: Array[Dictionary] = []
var _tiles: Array[GameTile] = []
var _cards: Array[HomeCard] = []
var _fallback_heroes: Dictionary = {}  # id -> ảnh nền dải màu (cache)
var _shown_hero_id: String = ""

var _held_dir: Vector2i = Vector2i.ZERO
var _repeat_timer: float = 0.0
var _row_tween: Tween
var _hero_tween: Tween
# Bỏ qua input tới hết khung hình này (tránh một lần bấm bị xử lý 2 lần khi vừa đóng dialog).
var _ignore_input_until_frame: int = -1

@onready var _hero_back: TextureRect = $HeroBack
@onready var _hero_front: TextureRect = $HeroFront
@onready var _clock_label: Label = $TopBar/ClockLabel
@onready var _title_label: Label = $InfoBox/TitleLabel
@onready var _subtitle_label: Label = $InfoBox/SubtitleLabel
@onready var _game_track: Control = $GameRow/Track
@onready var _card_track: Control = $CardRow/Track
@onready var _prompt_label: Label = $PromptLabel
@onready var _toast: Toast = $Toast
@onready var _add_dialog: AddGameDialog = $AddGameDialog
@onready var _options_dialog: GameOptionsDialog = $GameOptionsDialog
@onready var _clock_timer: Timer = $ClockTimer


func _ready() -> void:
	_build_card_row()
	_rebuild_game_row("")

	# Nối signal với hàm xử lý (giống đăng ký callback).
	_clock_timer.timeout.connect(_update_clock)
	InputMode.input_mode_changed.connect(_on_input_mode_changed)
	Library.library_changed.connect(_on_library_changed)
	Artwork.art_loaded.connect(_on_art_loaded)
	GameRunner.game_exited.connect(_on_game_exited)
	GameRunner.launch_failed.connect(_on_launch_failed)
	_add_dialog.game_added.connect(_on_game_added)
	_add_dialog.closed.connect(_on_dialog_closed)
	_options_dialog.closed.connect(_on_dialog_closed)
	_options_dialog.play_requested.connect(_launch_game)
	_options_dialog.game_renamed.connect(
		func(title: String) -> void: _toast.show_message("Renamed to %s" % title)
	)
	_options_dialog.game_removed.connect(
		func(title: String) -> void: _toast.show_message("Removed %s from your library" % title)
	)
	# Kéo thả file từ Explorer vào cửa sổ launcher.
	get_window().files_dropped.connect(_on_files_dropped)

	_update_clock()
	_update_prompts()

	# Báo lỗi đọc file cấu hình (nếu có) thay vì im lặng.
	for error: String in [Settings.last_error, Library.last_error]:
		if error != "":
			_toast.show_message(error)


func _process(delta: float) -> void:
	if not _can_handle_input():
		_held_dir = Vector2i.ZERO
		return
	_handle_direction(delta)

	if Input.is_action_just_pressed("ui_accept"):
		_activate_current()
	elif Input.is_action_just_pressed("ui_cancel"):
		_go_back()
	elif Input.is_action_just_pressed("options"):
		_open_options()


# Home chỉ nhận điều khiển khi không có dialog, không có game đang chạy / đang khởi chạy.
func _can_handle_input() -> bool:
	return (
		not _add_dialog.visible
		and not _options_dialog.visible
		and not GameRunner.is_game_running
		and not GameRunner.is_launching
		and Engine.get_process_frames() > _ignore_input_until_frame
	)


# --- Dựng hai hàng ---------------------------------------------------------------

# Dựng lại hàng game từ Library. select_id: id game muốn chọn sau khi dựng ("" = mặc định).
func _rebuild_game_row(select_id: String) -> void:
	for tile: GameTile in _tiles:
		_game_track.remove_child(tile)
		tile.queue_free()  # xóa node (giống del, nhưng Godot xóa an toàn ở cuối khung hình)
	_tiles.clear()
	_game_items.clear()

	var games: Array[Dictionary] = Library.get_sorted_games()
	_game_items.append({
		"kind": "library",
		"id": LIBRARY_ITEM_ID,
		"title": "Library",
		"subtitle": (
			"%d games" % games.size() if not games.is_empty()
			else "No games yet   •   Use the Add Game card below to add one"
		),
		"colors": [Color("#3dd6f5"), Color("#0b2a3a")],
	})
	for game: Dictionary in games:
		_game_items.append({
			"kind": "game",
			"id": game["id"],
			"title": game["title"],
			"subtitle": _last_played_text(game.get("last_played")),
			"colors": Artwork.colors_for(game["id"]),
		})

	for i in _game_items.size():
		var item: Dictionary = _game_items[i]
		var tile: GameTile = GAME_TILE_SCENE.instantiate()
		_game_track.add_child(tile)  # add_child TRƯỚC, setup SAU (xem game_tile.gd)
		tile.setup(item, i, Artwork.make_gradient(item["colors"], false))
		tile.hovered.connect(_on_tile_hovered)
		tile.clicked.connect(_on_tile_clicked)
		tile.options_requested.connect(_on_tile_options_requested)
		tile.wheel_scrolled.connect(_on_tile_wheel_scrolled)
		_tiles.append(tile)
		if item["kind"] == "game":
			_apply_cover(tile)

	# Chọn lại game cũ nếu còn. Nếu game đó vừa bị gỡ thì giữ nguyên vị trí (chọn game kế bên).
	# Lần dựng đầu (select_id rỗng) thì chọn game đầu tiên (ô 0 là "Library").
	var previous_index: int = _game_index
	var first_game: int = 1 if _game_items.size() > 1 else 0
	_game_index = first_game
	if select_id != "":
		_game_index = clampi(previous_index, first_game, _game_items.size() - 1)
	for i in _game_items.size():
		if _game_items[i]["id"] == select_id:
			_game_index = i
	_shown_hero_id = ""
	_refresh(false)


func _apply_cover(tile: GameTile) -> void:
	var game_id: String = tile.data["id"]
	if Artwork.has_cached(game_id, "cover"):
		var cover: Texture2D = Artwork.get_cached(game_id, "cover")
		if cover != null:
			tile.set_cover(cover)
	else:
		Artwork.request(game_id, "cover")  # nạp ở nền, xong sẽ gọi _on_art_loaded


func _build_card_row() -> void:
	_card_items = [
		{
			"id": "recent",
			"title": "Recently Played",
			"subtitle": "Jump back into your games",
			"colors": [Color("#ff8a65"), Color("#3a1408")],
		},
		{
			"id": "all_games",
			"title": "All Games",
			"subtitle": "Browse your whole library",
			"colors": [Color("#7986cb"), Color("#121633")],
		},
		{
			"id": "settings",
			"title": "Settings",
			"subtitle": "Library path and audio",
			"colors": [Color("#90a4ae"), Color("#1c2529")],
		},
		{
			"id": "add_game",
			"title": "Add Game",
			"subtitle": "Choose an .exe or install from disc",
			"icon": "+",
			"colors": [Color("#3dd6f5"), Color("#06303d")],
		},
	]
	for i in _card_items.size():
		var item: Dictionary = _card_items[i]
		var card: HomeCard = HOME_CARD_SCENE.instantiate()
		_card_track.add_child(card)
		card.position = Vector2(i * (CARD_SIZE.x + CARD_GAP), 0)
		card.size = CARD_SIZE
		card.setup(item, i, Artwork.make_gradient(item["colors"], false))
		card.hovered.connect(_on_card_hovered)
		card.clicked.connect(_on_card_clicked)
		card.wheel_scrolled.connect(_on_card_wheel_scrolled)
		_cards.append(card)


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
		if _row == Row.GAMES:
			_select_game(_game_index + dir.x)
		else:
			_select_card(_card_index + dir.x)
	elif dir.y > 0 and _row == Row.GAMES:
		_set_row(Row.CARDS)
	elif dir.y < 0 and _row == Row.CARDS:
		_set_row(Row.GAMES)


func _select_game(new_index: int) -> void:
	new_index = clampi(new_index, 0, _game_items.size() - 1)
	if new_index == _game_index and _row == Row.GAMES:
		return
	_game_index = new_index
	_row = Row.GAMES
	Sfx.play("move")
	_refresh(true)


func _select_card(new_index: int) -> void:
	new_index = clampi(new_index, 0, _card_items.size() - 1)
	if new_index == _card_index and _row == Row.CARDS:
		return
	_card_index = new_index
	_row = Row.CARDS
	Sfx.play("move")
	_refresh(true)


func _set_row(row: Row) -> void:
	if row == _row:
		return
	_row = row
	Sfx.play("move")
	_refresh(true)


# --- Hành động -------------------------------------------------------------------

func _activate_current() -> void:
	if _row == Row.GAMES:
		var item: Dictionary = _game_items[_game_index]
		if item["kind"] == "library":
			Sfx.play("select")
			_toast.show_message("The Library view is coming in a later phase")
		else:
			_launch_game(item["id"])
	else:
		Sfx.play("select")
		var card: Dictionary = _card_items[_card_index]
		if card["id"] == "add_game":
			_add_dialog.open()
		else:
			_toast.show_message("%s is coming in a later phase" % card["title"])


func _launch_game(game_id: String) -> void:
	var game: Dictionary = Library.find_game(game_id)
	if game.is_empty():
		return
	Sfx.play("select")
	_toast.show_message("Starting %s…" % game["title"])
	GameRunner.launch(game)


func _go_back() -> void:
	# Back ở hàng thẻ: lên lại hàng game. Ở hàng game: về game đầu tiên.
	if _row == Row.CARDS:
		_row = Row.GAMES
	elif _game_index != 1 and _game_items.size() > 1:
		_game_index = 1
	else:
		return
	Sfx.play("back")
	_refresh(true)


func _open_options() -> void:
	if _row != Row.GAMES or _game_items[_game_index]["kind"] != "game":
		return
	var game: Dictionary = Library.find_game(_game_items[_game_index]["id"])
	if game.is_empty():
		return
	Sfx.play("select")
	_options_dialog.open(game)


# --- Cập nhật hiển thị -----------------------------------------------------------

func _refresh(animate: bool) -> void:
	_layout_game_row(animate)
	for card: HomeCard in _cards:
		card.set_selected(_row == Row.CARDS and card.index == _card_index)

	var item: Dictionary = _game_items[_game_index] if _row == Row.GAMES else _card_items[_card_index]
	_title_label.text = item["title"]
	_subtitle_label.text = item["subtitle"]

	# Ảnh nền luôn theo game đang chọn ở hàng game (kể cả khi đang ở hàng thẻ).
	_show_hero(_game_items[_game_index], animate)


# Xếp lại vị trí và kích thước các tile: tile đang chọn to hơn, các tile khác nhỏ.
# Tile canh đáy (chân bằng nhau). Cả hàng trượt sao cho tile đang chọn nằm ở ô thứ 2
# (giữ ô "Library" nhìn thấy được khi ở đầu hàng).
func _layout_game_row(animate: bool) -> void:
	if _row_tween:
		_row_tween.kill()
	if animate:
		# set_parallel(true): mọi tween_property bên dưới chạy CÙNG LÚC thay vì lần lượt.
		_row_tween = create_tween().set_parallel(true)
		_row_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	var x: float = 0.0
	var selected_x: float = 0.0
	for tile: GameTile in _tiles:
		var is_current: bool = tile.index == _game_index
		var side: float = TILE_BIG if is_current else TILE_SMALL
		if is_current:
			selected_x = x
		var target_pos := Vector2(x, TILE_BIG - side)
		var target_size := Vector2(side, side)
		if animate:
			_row_tween.tween_property(tile, "position", target_pos, SLIDE_TIME)
			_row_tween.tween_property(tile, "size", target_size, SLIDE_TIME)
		else:
			tile.position = target_pos
			tile.size = target_size
		tile.set_selected(is_current, _row == Row.GAMES)
		x += side + TILE_GAP

	var track_x: float = minf(ROW_LEFT, ROW_LEFT + TILE_SMALL + TILE_GAP - selected_x)
	if animate:
		_row_tween.tween_property(_game_track, "position:x", track_x, SLIDE_TIME)
	else:
		_game_track.position.x = track_x


# Chuyển ảnh nền: ảnh cũ nằm ở lớp sau, ảnh mới hiện dần ở lớp trước.
# Thứ tự ưu tiên: hero.jpg của game > ảnh bìa làm mờ > dải màu tự sinh (CLAUDE.md mục 8.2).
func _show_hero(item: Dictionary, animate: bool) -> void:
	var id: String = item["id"]
	if id == _shown_hero_id:
		return
	_shown_hero_id = id

	var texture: Texture2D = null
	if item["kind"] == "game":
		if Artwork.has_cached(id, "hero"):
			texture = Artwork.get_cached(id, "hero")
		else:
			Artwork.request(id, "hero")  # nạp xong sẽ gọi _on_art_loaded và chuyển ảnh lại
	if texture == null:
		if not _fallback_heroes.has(id):
			_fallback_heroes[id] = Artwork.make_gradient(item["colors"], true)
		texture = _fallback_heroes[id]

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


func _update_clock() -> void:
	var now: Dictionary = Time.get_time_dict_from_system()
	_clock_label.text = "%02d:%02d" % [now["hour"], now["minute"]]


func _update_prompts() -> void:
	_prompt_label.text = "%s  Select      %s  Back      %s  Options" % [
		InputMode.prompt_for("ui_accept"),
		InputMode.prompt_for("ui_cancel"),
		InputMode.prompt_for("options"),
	]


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


func _current_game_id() -> String:
	return str(_game_items[_game_index]["id"]) if _game_index < _game_items.size() else ""


# --- Xử lý signal từ autoload / dialog -----------------------------------------------

func _on_input_mode_changed(_mode: int) -> void:
	_update_prompts()


func _on_library_changed() -> void:
	_rebuild_game_row(_current_game_id())


func _on_art_loaded(game_id: String, slot: String, texture: Texture2D) -> void:
	if slot == "cover":
		for tile: GameTile in _tiles:
			if tile.data.get("id") == game_id:
				tile.set_cover(texture)
	elif slot == "hero" and game_id == _current_game_id():
		_shown_hero_id = ""  # buộc _show_hero vẽ lại với ảnh vừa nạp
		_show_hero(_game_items[_game_index], true)


func _on_game_exited(_game_id: String) -> void:
	# Bỏ qua phím còn đọng lại từ lúc chơi game (ví dụ nút A vừa bấm để thoát game).
	_ignore_input_until_frame = Engine.get_process_frames() + 10


func _on_launch_failed(_game_id: String, message: String) -> void:
	_toast.show_message(message)


func _on_game_added(entry: Dictionary) -> void:
	_rebuild_game_row(entry["id"])  # chọn luôn game vừa thêm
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
	_toast.show_message("Drop an .exe file to add a game")


# --- Xử lý signal từ tile / thẻ (chuột) ----------------------------------------------

func _on_tile_hovered(tile: GameTile) -> void:
	# Chỉ nhận hover khi chuột thật sự di chuyển (xem InputMode.mouse_recently_moved).
	if _can_handle_input() and InputMode.mouse_recently_moved():
		_select_game(tile.index)


func _on_tile_clicked(tile: GameTile) -> void:
	if _can_handle_input():
		_select_game(tile.index)
		_activate_current()


func _on_tile_options_requested(tile: GameTile) -> void:
	if _can_handle_input():
		_select_game(tile.index)
		_open_options()


func _on_tile_wheel_scrolled(_tile: GameTile, direction: int) -> void:
	if _can_handle_input():
		_select_game(_game_index + direction)


func _on_card_hovered(card: HomeCard) -> void:
	if _can_handle_input() and InputMode.mouse_recently_moved():
		_select_card(card.index)


func _on_card_clicked(card: HomeCard) -> void:
	if _can_handle_input():
		_select_card(card.index)
		_activate_current()


func _on_card_wheel_scrolled(_card: HomeCard, direction: int) -> void:
	if _can_handle_input():
		_select_card(_card_index + direction)
