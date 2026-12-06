# Artwork — autoload nạp ảnh của game từ <thư viện>/games/<id>/art/ (CLAUDE.md mục 8.2).
#
# Các "ô ảnh" (slot): cover (tile), hero (nền lớn), logo, card (thẻ ngang).
# Tên file: <slot>.png / .jpg / .jpeg / .webp — ví dụ art/cover.png, art/hero.jpg.
#
# Ảnh được đọc và thu nhỏ trong LUỒNG PHỤ (WorkerThreadPool) để giao diện không bị giật.
# Xong thì phát signal art_loaded. Không có ảnh thì dùng ảnh dải màu sinh tự động.
#
# Cách dùng:
#   if Artwork.has_cached(id, "cover"): tex = Artwork.get_cached(id, "cover")   # null = không có ảnh
#   else: Artwork.request(id, "cover")   # rồi chờ signal art_loaded
#
# Ghi chú cho người quen Python: WorkerThreadPool giống concurrent.futures.ThreadPoolExecutor.
# Từ luồng phụ KHÔNG được đụng vào node/giao diện, nên kết quả được gửi về luồng chính
# bằng call_deferred() (giống loop.call_soon_threadsafe trong asyncio).
extends Node

signal art_loaded(game_id: String, slot: String, texture: Texture2D)

const EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp"]

# Kích thước tối đa sau khi thu nhỏ, theo từng slot.
const MAX_SIZE: Dictionary = {
	"cover": Vector2i(600, 600),
	"hero": Vector2i(1920, 1080),
	"logo": Vector2i(800, 400),
	"card": Vector2i(1280, 720),
}

# Thiếu hero thì lấy ảnh bìa thu thật nhỏ cỡ này rồi phóng to lên: tạo hiệu ứng mờ (blur) rẻ tiền.
const BLUR_SIZE: Vector2i = Vector2i(64, 36)

# Các cặp màu (sáng, tối) cho ảnh tự sinh khi game chưa có ảnh.
const PALETTE: Array = [
	["#ff3d81", "#2a0845"], ["#4fc3f7", "#0d1b3d"], ["#ffb74d", "#3e1f0d"],
	["#b3e5fc", "#1a3a52"], ["#ffd54f", "#6d3a00"], ["#26c6da", "#002a3a"],
	["#aed581", "#1b3d1f"], ["#e57373", "#2b0f0f"], ["#ba68c8", "#1a0a2e"],
	["#80cbc4", "#0f2b2a"],
]

var _cache: Dictionary = {}  # "id/slot" -> Texture2D, hoặc null nếu không có file ảnh
var _tasks: Dictionary = {}  # "id/slot" -> id của task trong WorkerThreadPool


func has_cached(game_id: String, slot: String) -> bool:
	return _cache.has(_key(game_id, slot))


func get_cached(game_id: String, slot: String) -> Texture2D:
	return _cache.get(_key(game_id, slot))


# Yêu cầu nạp ảnh ở nền. Có ảnh thì sau đó phát art_loaded; không có thì ghi null vào cache.
func request(game_id: String, slot: String) -> void:
	var key: String = _key(game_id, slot)
	if _cache.has(key) or _tasks.has(key):
		return
	var path: String = find_art_file(game_id, slot)
	var blur: bool = false
	if path == "" and slot == "hero":
		path = find_art_file(game_id, "cover")
		blur = true
	if path == "":
		_cache[key] = null
		return
	_tasks[key] = WorkerThreadPool.add_task(_load_in_thread.bind(key, game_id, slot, path, blur))


# Xóa cache của một game (dùng khi người dùng đổi ảnh, Giai đoạn 4).
func clear_cache(game_id: String) -> void:
	for slot: String in MAX_SIZE:
		_cache.erase(_key(game_id, slot))


func find_art_file(game_id: String, slot: String) -> String:
	var folder: String = Library.art_dir(game_id)
	for ext: String in EXTENSIONS:
		var path: String = folder.path_join("%s.%s" % [slot, ext])
		if FileAccess.file_exists(path):
			return path
	return ""


# Cặp màu cố định cho một game (cùng id thì luôn cùng màu).
func colors_for(game_id: String) -> Array:
	var pair: Array = PALETTE[absi(game_id.hash()) % PALETTE.size()]
	return [Color(pair[0]), Color(pair[1])]


# Ảnh dải màu tự sinh: radial = tỏa tròn (nền lớn), không radial = chéo (tile/thẻ).
func make_gradient(colors: Array, radial: bool) -> Texture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, colors[0])
	gradient.set_color(1, colors[1])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 256
	texture.height = 256
	if radial:
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.7, 0.3)
		texture.fill_to = Vector2(1.4, 1.2)
	else:
		texture.fill_from = Vector2(0.0, 0.0)
		texture.fill_to = Vector2(1.0, 1.0)
	return texture


# --- Chạy trong luồng phụ: chỉ xử lý Image, không đụng node ----------------------

func _load_in_thread(key: String, game_id: String, slot: String, path: String, blur: bool) -> void:
	var image := Image.new()
	if image.load(path) != OK:
		call_deferred("_on_loaded", key, game_id, slot, null)
		return
	if blur:
		image = _make_blurred(image)
	else:
		_fit_inside(image, MAX_SIZE[slot])
	call_deferred("_on_loaded", key, game_id, slot, image)


func _fit_inside(image: Image, max_size: Vector2i) -> void:
	var w: int = image.get_width()
	var h: int = image.get_height()
	if w <= max_size.x and h <= max_size.y:
		return
	var ratio: float = minf(float(max_size.x) / w, float(max_size.y) / h)
	image.resize(maxi(1, int(w * ratio)), maxi(1, int(h * ratio)), Image.INTERPOLATE_LANCZOS)


# Cắt giữa ảnh theo tỉ lệ 16:9 rồi thu thật nhỏ. Khi hiển thị toàn màn hình, Godot phóng to
# với bộ lọc mượt (linear) nên ảnh trông mờ — đủ làm nền khi chưa có hero.jpg.
func _make_blurred(image: Image) -> Image:
	var w: int = image.get_width()
	var h: int = image.get_height()
	var target_ratio: float = 16.0 / 9.0
	var rect := Rect2i(0, 0, w, h)
	if float(w) / h > target_ratio:
		rect.size.x = int(h * target_ratio)
		rect.position.x = (w - rect.size.x) / 2
	else:
		rect.size.y = int(w / target_ratio)
		rect.position.y = (h - rect.size.y) / 2
	var cropped: Image = image.get_region(rect)
	cropped.resize(BLUR_SIZE.x, BLUR_SIZE.y, Image.INTERPOLATE_BILINEAR)
	return cropped


# --- Quay về luồng chính ---------------------------------------------------------

func _on_loaded(key: String, game_id: String, slot: String, image: Image) -> void:
	if _tasks.has(key):
		WorkerThreadPool.wait_for_task_completion(_tasks[key])  # task đã xong, chỉ để giải phóng
		_tasks.erase(key)
	if image == null:
		push_warning("Artwork: không đọc được ảnh %s cho game %s" % [slot, game_id])
		_cache[key] = null
		return
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	_cache[key] = texture
	art_loaded.emit(game_id, slot, texture)


func _exit_tree() -> void:
	# Chờ các task còn chạy trước khi thoát, tránh cảnh báo rò rỉ luồng.
	for task_id: int in _tasks.values():
		WorkerThreadPool.wait_for_task_completion(task_id)


func _key(game_id: String, slot: String) -> String:
	return "%s/%s" % [game_id, slot]
