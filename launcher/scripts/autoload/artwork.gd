# Artwork — autoload nạp ảnh của game từ <thư viện>/games/<id>/art/ (CLAUDE.md mục 8.2).
#
# Mỗi game chỉ cần MỘT ảnh: art/cover.jpg (hoặc .png / .jpeg / .webp), BẮT BUỘC đúng 1920×1080.
# Ảnh khác kích thước bị từ chối khi import, và bị bỏ qua (coi như chưa có ảnh) khi nạp.
# Ảnh này dùng cho cả tile trên hàng game lẫn ảnh nền toàn màn hình.
# Từ một ảnh, launcher tạo 2 kích thước:
#   "thumb" : bản nhỏ 480×270 cho tile (nạp cho mọi game, tốn ít bộ nhớ)
#   "full"  : bản lớn tối đa 1920×1080 cho ảnh nền (chỉ giữ vài game gần nhất trong bộ nhớ)
#
# Ảnh được đọc và thu nhỏ trong LUỒNG PHỤ (WorkerThreadPool) để giao diện không bị giật.
# Xong thì phát signal art_loaded. Không có ảnh thì dùng ảnh dải màu sinh tự động.
#
# Đổi ảnh (Giai đoạn 4):
#   Artwork.set_cover_from_file(id, "C:/Pictures/abc.png")  # kiểm tra 1920×1080, lưu cover.jpg
#   Artwork.remove_cover(id)                                 # quay về ảnh dải màu tự sinh
#   Artwork.reload_cover(id)                                 # kiểm tra file tự chép vào
#   → xong thì phát cover_changed(id, message), lỗi thì phát cover_failed(id, message)
#     (message là câu thông báo tiếng Anh để hiện toast)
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
signal cover_changed(game_id: String, message: String)
signal cover_failed(game_id: String, message: String)

const EXTENSIONS: Array[String] = ["jpg", "png", "jpeg", "webp"]
# Định dạng ảnh nhận khi người dùng chọn / kéo thả (bmp, tga cũng đọc được).
const IMPORT_EXTENSIONS: Array[String] = ["jpg", "jpeg", "png", "webp", "bmp", "tga"]
const JPG_QUALITY: float = 0.9
# Kích thước bắt buộc của ảnh bìa.
const REQUIRED_SIZE: Vector2i = Vector2i(1920, 1080)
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
var _import_tasks: Dictionary = {}  # game_id -> task đang lưu ảnh mới
# "id/size" của các task nạp ảnh CŨ (ảnh vừa bị thay khi task đang chạy): kết quả bị bỏ đi.
var _stale: Dictionary = {}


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
		var key: String = _key(game_id, size)
		_cache.erase(key)
		_full_order.erase(key)
		if _tasks.has(key):
			_stale[key] = true  # đang nạp ảnh cũ: kết quả sẽ bị bỏ khi xong


# File này có phải ảnh launcher nhận được không (theo đuôi file).
func is_image_file(path: String) -> bool:
	return IMPORT_EXTENSIONS.has(path.get_extension().to_lower())


# Đặt ảnh bìa từ một file bất kỳ trên máy. Chạy ở nền, xong phát cover_changed / cover_failed.
func set_cover_from_file(game_id: String, source_path: String) -> void:
	if _import_tasks.has(game_id):
		return  # đang lưu một ảnh khác cho game này
	if not is_image_file(source_path):
		cover_failed.emit(game_id, "Use a JPG, PNG or WebP image")
		return
	var folder: String = Library.art_dir(game_id)
	_import_tasks[game_id] = WorkerThreadPool.add_task(
		_import_in_thread.bind(game_id, source_path, folder)
	)


# Xóa ảnh bìa của game: launcher quay về ảnh dải màu tự sinh.
func remove_cover(game_id: String) -> void:
	_delete_cover_files(Library.art_dir(game_id))
	clear_cache(game_id)
	cover_changed.emit(game_id, "Artwork removed")


# Đọc lại ảnh từ thư mục art/ (sau khi người dùng tự chép file cover.jpg vào).
func reload_cover(game_id: String) -> void:
	clear_cache(game_id)
	var path: String = find_cover_file(game_id)
	if path == "":
		cover_failed.emit(game_id, "No cover.jpg in the artwork folder")
		return
	if _import_tasks.has(game_id):
		return
	# Đọc ảnh để kiểm tra kích thước: chạy ở luồng phụ như mọi lần đọc ảnh khác.
	_import_tasks[game_id] = WorkerThreadPool.add_task(_check_in_thread.bind(game_id, path))


# Câu báo lỗi khi ảnh sai kích thước, rỗng nếu đúng 1920×1080.
func size_error(image: Image) -> String:
	if image.get_size() == REQUIRED_SIZE:
		return ""
	return "Use a 1920 × 1080 image (this one is %d × %d)" % [image.get_width(), image.get_height()]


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
	# Ảnh sai kích thước bị bỏ qua: game hiện ảnh dải màu như khi chưa có ảnh.
	if image.load(path) != OK or image.get_size() != REQUIRED_SIZE:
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


# Đọc ảnh nguồn, kiểm tra đúng 1920×1080, lưu thành art/cover.jpg (xóa cover.* cũ).
# Lưu thành JPG để ảnh nào cũng nạp nhanh như nhau (PNG 4K có thể nặng hàng chục MB).
func _import_in_thread(game_id: String, source_path: String, folder: String) -> void:
	var image := Image.new()
	if image.load(source_path) != OK:
		call_deferred("_on_imported", game_id, "Could not read this image")
		return
	var error: String = size_error(image)
	if error != "":
		call_deferred("_on_imported", game_id, error)
		return
	if image.detect_alpha() != Image.ALPHA_NONE:
		# JPG không có độ trong suốt: đặt ảnh lên nền đen trước khi lưu.
		# blend_rect cần 2 ảnh cùng định dạng, nên nền đen cũng là RGBA rồi mới đổi sang RGB.
		image.convert(Image.FORMAT_RGBA8)
		var flat := Image.create(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
		flat.fill(Color.BLACK)
		flat.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
		flat.convert(Image.FORMAT_RGB8)
		image = flat
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		call_deferred("_on_imported", game_id, "Could not create the artwork folder")
		return
	# Ghi ra file tạm trước, thành công mới thay ảnh cũ (giống cách ghi JSON an toàn).
	var temp_path: String = folder.path_join("cover.tmp.jpg")
	if image.save_jpg(temp_path, JPG_QUALITY) != OK:
		call_deferred("_on_imported", game_id, "Could not save the artwork")
		return
	_delete_cover_files(folder)
	if DirAccess.rename_absolute(temp_path, folder.path_join("cover.jpg")) != OK:
		call_deferred("_on_imported", game_id, "Could not save the artwork")
		return
	call_deferred("_on_imported", game_id, "")


func _check_in_thread(game_id: String, path: String) -> void:
	var image := Image.new()
	var error: String = "Could not read cover.jpg"
	if image.load(path) == OK:
		error = size_error(image)
	call_deferred("_on_checked", game_id, error)


func _delete_cover_files(folder: String) -> void:
	for ext: String in EXTENSIONS:
		var path: String = folder.path_join("cover.%s" % ext)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


# --- Quay về luồng chính ---------------------------------------------------------


func _on_imported(game_id: String, error: String) -> void:
	if _import_tasks.has(game_id):
		WorkerThreadPool.wait_for_task_completion(_import_tasks[game_id])
		_import_tasks.erase(game_id)
	if error != "":
		push_warning("Artwork: không lưu được ảnh cho game %s: %s" % [game_id, error])
		cover_failed.emit(game_id, error)
		return
	clear_cache(game_id)
	cover_changed.emit(game_id, "Artwork updated")


func _on_checked(game_id: String, error: String) -> void:
	if _import_tasks.has(game_id):
		WorkerThreadPool.wait_for_task_completion(_import_tasks[game_id])
		_import_tasks.erase(game_id)
	if error != "":
		cover_failed.emit(game_id, error)
		return
	cover_changed.emit(game_id, "Artwork reloaded")


func _on_loaded(key: String, game_id: String, size: String, image: Image) -> void:
	if _tasks.has(key):
		WorkerThreadPool.wait_for_task_completion(_tasks[key])  # task đã xong, chỉ để giải phóng
		_tasks.erase(key)
	if _stale.has(key):
		# Ảnh vừa bị thay trong lúc nạp: bỏ kết quả cũ và nạp lại từ file mới.
		_stale.erase(key)
		request(game_id, size)
		return
	if image == null:
		push_warning(
			"Artwork: ảnh bìa của game %s không đọc được hoặc không phải 1920×1080" % game_id
		)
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
	for task_id: int in _tasks.values() + _import_tasks.values():
		WorkerThreadPool.wait_for_task_completion(task_id)


func _key(game_id: String, size: String) -> String:
	return "%s/%s" % [game_id, size]
