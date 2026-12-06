# Artwork — autoload nạp ảnh của game từ <thư viện>/games/<id>/art/ (CLAUDE.md mục 8.2).
#
# Mỗi game chỉ cần MỘT ảnh: art/cover.jpg (hoặc .png / .jpeg / .webp), khuyến nghị 1920×1080.
# Ảnh này dùng cho cả tile trên hàng game lẫn ảnh nền toàn màn hình.
# Từ một ảnh, launcher tạo 2 kích thước:
#   "thumb" : bản nhỏ 480×270 cho tile (nạp cho mọi game, tốn ít bộ nhớ)
#   "full"  : bản lớn tối đa 1920×1080 cho ảnh nền (chỉ giữ vài game gần nhất trong bộ nhớ)
#
# Ảnh được đọc và thu nhỏ trong LUỒNG PHỤ (WorkerThreadPool) để giao diện không bị giật.
# Xong thì phát signal art_loaded. Không có ảnh thì dùng ảnh dải màu sinh tự động.
#
# Cách dùng:
#   if Artwork.has_cached(id, "thumb"):
#       tex = Artwork.get_cached(id, "thumb")   # null = không có ảnh
#   else: Artwork.request(id, "thumb")   # rồi chờ signal art_loaded
#
# Ghi chú cho người quen Python: WorkerThreadPool giống concurrent.futures.ThreadPoolExecutor.
# Từ luồng phụ KHÔNG được đụng vào node/giao diện, nên kết quả được gửi về luồng chính
# bằng call_deferred() (giống loop.call_soon_threadsafe trong asyncio).
extends Node

signal art_loaded(game_id: String, size: String, texture: Texture2D)

const EXTENSIONS: Array[String] = ["jpg", "png", "jpeg", "webp"]
const SIZES: Dictionary = {
	"thumb": Vector2i(480, 270),
	"full": Vector2i(1920, 1080),
}
# Số ảnh "full" tối đa giữ trong bộ nhớ (mỗi ảnh 1920×1080 tốn khoảng 8 MB).
const MAX_FULL_CACHED: int = 8

# Các cặp màu (sáng, tối) cho ảnh tự sinh khi game chưa có ảnh.
const PALETTE: Array = [
	["#ff3d81", "#2a0845"],
	["#4fc3f7", "#0d1b3d"],
	["#ffb74d", "#3e1f0d"],
	["#b3e5fc", "#1a3a52"],
	["#ffd54f", "#6d3a00"],
	["#26c6da", "#002a3a"],
	["#aed581", "#1b3d1f"],
	["#e57373", "#2b0f0f"],
	["#ba68c8", "#1a0a2e"],
	["#80cbc4", "#0f2b2a"],
]

var _cache: Dictionary = {}  # "id/size" -> Texture2D, hoặc null nếu game không có ảnh
var _tasks: Dictionary = {}  # "id/size" -> id của task trong WorkerThreadPool
var _full_order: Array[String] = []  # thứ tự nạp ảnh "full", để bỏ ảnh cũ nhất khi quá nhiều


func has_cached(game_id: String, size: String) -> bool:
	return _cache.has(_key(game_id, size))


func get_cached(game_id: String, size: String) -> Texture2D:
	return _cache.get(_key(game_id, size))


# Yêu cầu nạp ảnh ở nền. Có ảnh thì sau đó phát art_loaded; không có thì ghi null vào cache.
func request(game_id: String, size: String) -> void:
	var key: String = _key(game_id, size)
	if _cache.has(key) or _tasks.has(key):
		return
	var path: String = find_cover_file(game_id)
	if path == "":
		_cache[key] = null
		return
	_tasks[key] = WorkerThreadPool.add_task(_load_in_thread.bind(key, game_id, size, path))


# Xóa cache của một game (khi gỡ game hoặc người dùng đổi ảnh).
func clear_cache(game_id: String) -> void:
	for size: String in SIZES:
		_cache.erase(_key(game_id, size))
		_full_order.erase(_key(game_id, size))


func find_cover_file(game_id: String) -> String:
	var folder: String = Library.art_dir(game_id)
	for ext: String in EXTENSIONS:
		var path: String = folder.path_join("cover.%s" % ext)
		if FileAccess.file_exists(path):
			return path
	return ""


# Cặp màu cố định cho một game (cùng id thì luôn cùng màu).
func colors_for(game_id: String) -> Array:
	var pair: Array = PALETTE[absi(game_id.hash()) % PALETTE.size()]
	return [Color(pair[0]), Color(pair[1])]


# Ảnh dải màu tự sinh: radial = tỏa tròn (nền lớn), không radial = chéo (tile).
func make_gradient(colors: Array, radial: bool) -> Texture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, colors[0])
	gradient.set_color(1, colors[1])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 256
	texture.height = 144
	if radial:
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.75, 0.35)
		texture.fill_to = Vector2(1.4, 1.3)
	else:
		texture.fill_from = Vector2(0.0, 0.0)
		texture.fill_to = Vector2(1.0, 1.0)
	return texture


# --- Chạy trong luồng phụ: chỉ xử lý Image, không đụng node ----------------------


func _load_in_thread(key: String, game_id: String, size: String, path: String) -> void:
	var image := Image.new()
	if image.load(path) != OK:
		call_deferred("_on_loaded", key, game_id, size, null)
		return
	_fit_inside(image, SIZES[size])
	call_deferred("_on_loaded", key, game_id, size, image)


func _fit_inside(image: Image, max_size: Vector2i) -> void:
	var w: int = image.get_width()
	var h: int = image.get_height()
	if w <= max_size.x and h <= max_size.y:
		return
	var ratio: float = minf(float(max_size.x) / w, float(max_size.y) / h)
	image.resize(maxi(1, int(w * ratio)), maxi(1, int(h * ratio)), Image.INTERPOLATE_LANCZOS)


# --- Quay về luồng chính ---------------------------------------------------------


func _on_loaded(key: String, game_id: String, size: String, image: Image) -> void:
	if _tasks.has(key):
		WorkerThreadPool.wait_for_task_completion(_tasks[key])  # task đã xong, chỉ để giải phóng
		_tasks.erase(key)
	if image == null:
		push_warning("Artwork: không đọc được ảnh bìa của game %s" % game_id)
		_cache[key] = null
		return
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	_cache[key] = texture
	if size == "full":
		_full_order.append(key)
		while _full_order.size() > MAX_FULL_CACHED:
			_cache.erase(_full_order.pop_front())  # bỏ ảnh lớn cũ nhất khỏi bộ nhớ
	art_loaded.emit(game_id, size, texture)


func _exit_tree() -> void:
	# Chờ các task còn chạy trước khi thoát, tránh cảnh báo rò rỉ luồng.
	for task_id: int in _tasks.values():
		WorkerThreadPool.wait_for_task_completion(task_id)


func _key(game_id: String, size: String) -> String:
	return "%s/%s" % [game_id, size]
