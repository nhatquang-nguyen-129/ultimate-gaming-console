# Library — autoload quản lý library.json: danh sách game trong thư viện (CLAUDE.md mục 6.2).
#
# Launcher KHÔNG chép hay sửa file game. Mỗi entry chỉ trỏ tới file .exe (hoặc URI).
# Thư mục <thư viện>/games/<id>/art/ chỉ chứa ảnh của game.
#
# Cách dùng:
#   Library.get_sorted_games()        -> danh sách game, chơi gần nhất lên đầu
#   Library.add_game("Tên", "C:/Games/X/x.exe")
#   Library.library_changed.connect(...)  -> được báo mỗi khi danh sách thay đổi
extends Node

signal library_changed

const FORMAT_VERSION: int = 1

var games: Array[Dictionary] = []
var last_error: String = ""


func _ready() -> void:
	load_library()


func library_file() -> String:
	return Settings.library_dir().path_join("library.json")


func art_dir(game_id: String) -> String:
	return Settings.library_dir().path_join("games").path_join(game_id).path_join("art")


func load_library() -> void:
	games.clear()
	var path: String = library_file()
	if not FileAccess.file_exists(path):
		return  # chưa có thư viện: danh sách rỗng, sẽ tạo file khi thêm game đầu tiên
	var parsed: Variant = JsonFile.read(path)
	if not (parsed is Dictionary and parsed.get("games") is Array):
		last_error = "library.json could not be read"
		push_warning(last_error)
		return
	for entry: Variant in parsed["games"]:
		# Bỏ qua entry hỏng thay vì làm crash launcher.
		if (
			entry is Dictionary
			and entry.has("id")
			and entry.has("title")
			and entry.get("launch") is Dictionary
		):
			games.append(entry)
		else:
			push_warning("Library: bỏ qua một entry không hợp lệ: %s" % str(entry))


func save_library() -> bool:
	var error: Error = JsonFile.write(
		library_file(), {"format_version": FORMAT_VERSION, "games": games}
	)
	if error != OK:
		last_error = "Could not save the library (error %d)" % error
		push_warning(last_error)
		return false
	return true


# Game chơi gần nhất lên đầu; game chưa chơi xếp sau, game mới thêm trước.
func get_sorted_games() -> Array[Dictionary]:
	var result: Array[Dictionary] = games.duplicate()
	result.sort_custom(_played_before)
	return result


# Danh sách game cho từng tab ở Home:
#   "library"   : mọi game, xếp theo tên A→Z
#   "recent"    : game đã từng chơi, chơi gần nhất lên đầu
#   "favorites" : game được đánh dấu yêu thích, xếp theo tên
func get_games(view: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	match view:
		"recent":
			for game: Dictionary in get_sorted_games():
				if game.get("last_played") != null:
					result.append(game)
		"favorites":
			for game: Dictionary in games:
				if game.get("favorite", false):
					result.append(game)
			result.sort_custom(_title_before)
		_:
			result = games.duplicate()
			result.sort_custom(_title_before)
	return result


func set_favorite(game_id: String, favorite: bool) -> bool:
	var game: Dictionary = find_game(game_id)
	if game.is_empty():
		return false
	game["favorite"] = favorite
	if not save_library():
		game["favorite"] = not favorite
		return false
	library_changed.emit()
	return true


# Cộng thêm thời gian chơi (giây) sau mỗi lần chơi. GameRunner gọi khi game thoát.
func add_play_time(game_id: String, seconds: int) -> void:
	var game: Dictionary = find_game(game_id)
	if game.is_empty() or seconds <= 0:
		return
	game["play_time"] = int(game.get("play_time", 0)) + seconds
	save_library()
	library_changed.emit()


func find_game(game_id: String) -> Dictionary:
	for game: Dictionary in games:
		if game["id"] == game_id:
			return game
	return {}


# Thêm game mới. Trả về entry vừa tạo, hoặc {} nếu lưu thất bại (xem last_error).
func add_game(
	title: String, target: String, args: Array = [], working_dir: String = ""
) -> Dictionary:
	title = title.strip_edges()
	var is_uri: bool = target.contains("://") and not target.begins_with("file://")
	var entry: Dictionary = {
		"id": _unique_id(title),
		"title": title,
		"launch":
		{
			"kind": "uri" if is_uri else "exe",
			"target": target.replace("\\", "/"),
			"args": args,
			"working_dir": working_dir,
			"wait_process": "",
		},
		"added_at": _now(),
		"last_played": null,
		"play_count": 0,
		"play_time": 0,
		"favorite": false,
	}
	games.append(entry)
	if not save_library():
		games.pop_back()
		return {}
	library_changed.emit()
	return entry


# Đổi tên game. Trả về true nếu lưu thành công.
func rename_game(game_id: String, new_title: String) -> bool:
	var game: Dictionary = find_game(game_id)
	new_title = new_title.strip_edges()
	if game.is_empty() or new_title == "":
		return false
	var old_title: String = game["title"]
	game["title"] = new_title
	if not save_library():
		game["title"] = old_title
		return false
	library_changed.emit()
	return true


# Gỡ game khỏi launcher: xóa entry trong library.json và thư mục ảnh games/<id>/ của launcher.
# TUYỆT ĐỐI KHÔNG đụng tới file game (file .exe và thư mục cài game vẫn còn nguyên).
func remove_game(game_id: String) -> bool:
	var index: int = -1
	for i in games.size():
		if games[i]["id"] == game_id:
			index = i
	if index == -1:
		return false
	var removed: Dictionary = games[index]
	games.remove_at(index)
	if not save_library():
		games.insert(index, removed)
		return false
	_delete_game_folder(game_id)
	Artwork.clear_cache(game_id)
	library_changed.emit()
	return true


# Xóa thư mục <thư viện>/games/<id>/ (chỉ chứa ảnh do launcher quản lý).
func _delete_game_folder(game_id: String) -> void:
	var games_root: String = Settings.library_dir().path_join("games")
	var folder: String = games_root.path_join(game_id)
	# Chốt an toàn: id phải hợp lệ và thư mục phải nằm đúng trong games/ của thư viện.
	if game_id == "" or game_id.contains("/") or game_id.contains("\\") or game_id.contains(".."):
		push_warning("Library: id không hợp lệ, không xóa thư mục: %s" % game_id)
		return
	if not folder.begins_with(games_root + "/") or not DirAccess.dir_exists_absolute(folder):
		return
	_delete_recursive(folder)


# Xóa thư mục và mọi thứ bên trong (giống shutil.rmtree trong Python).
func _delete_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		push_warning("Library: không mở được %s để xóa" % path)
		return
	for file_name: String in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub_dir: String in dir.get_directories():
		_delete_recursive(path.path_join(sub_dir))
	DirAccess.remove_absolute(path)


# Ghi nhận vừa chơi game: cập nhật thời điểm và số lần chơi.
func mark_played(game_id: String) -> void:
	var game: Dictionary = find_game(game_id)
	if game.is_empty():
		return
	game["last_played"] = _now()
	game["play_count"] = int(game.get("play_count", 0)) + 1
	save_library()
	library_changed.emit()


# Hàm so sánh cho sort_custom: trả về true nếu a phải đứng trước b.
func _played_before(a: Dictionary, b: Dictionary) -> bool:
	var a_played: String = "" if a.get("last_played") == null else str(a["last_played"])
	var b_played: String = "" if b.get("last_played") == null else str(b["last_played"])
	if a_played != b_played:
		return a_played > b_played  # chuỗi ISO "2026-12-06T20:00:00" so sánh được như ngày giờ
	return str(a.get("added_at", "")) > str(b.get("added_at", ""))


func _title_before(a: Dictionary, b: Dictionary) -> bool:
	return str(a["title"]).naturalnocasecmp_to(str(b["title"])) < 0


# Tạo id từ tên game: "Age of Empires II" -> "age-of-empires-ii"; trùng thì thêm "-2", "-3"...
func _unique_id(title: String) -> String:
	var regex := RegEx.new()
	regex.compile("[^a-z0-9]+")
	var base: String = (
		regex.sub(title.to_lower(), "-", true).strip_edges().trim_prefix("-").trim_suffix("-")
	)
	if base == "":
		base = "game"
	var candidate: String = base
	var counter: int = 2
	while not find_game(candidate).is_empty():
		candidate = "%s-%d" % [base, counter]
		counter += 1
	return candidate


func _now() -> String:
	return Time.get_datetime_string_from_system()  # giờ địa phương, dạng 2026-12-06T20:00:00
