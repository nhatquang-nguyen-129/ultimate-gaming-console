# GameFinder — autoload tìm game đã cài trên máy để thêm vào thư viện bằng gamepad
# (CLAUDE.md mục 8.1).
#
# Hai nguồn:
#   1. Shortcut .lnk trên Desktop và Start Menu (của người dùng và của mọi người dùng).
#      Đọc bằng PowerShell (COM WScript.Shell) vì Godot không đọc được file .lnk.
#   2. Quét thư mục: mỗi thư mục con trong scan_folders (settings.json) và vài thư mục game
#      phổ biến được coi là MỘT game; chọn file .exe hợp lý nhất trong đó.
#
# Tất cả chạy trong luồng phụ. Xong thì phát search_finished(results), mỗi kết quả là:
#   {"title", "target", "args", "working_dir", "source": "shortcut"|"folder", "created": unix}
# Game đã có trong thư viện bị loại khỏi kết quả.
#
# Cách dùng:
#   GameFinder.search_finished.connect(...)
#   GameFinder.search()            # tìm tất cả
#   GameFinder.search(since_unix)  # chỉ lấy shortcut tạo sau mốc này (dùng sau khi cài từ đĩa)
extends Node

signal search_finished(results: Array)

# Thư mục game phổ biến, quét thêm nếu tồn tại (ngoài scan_folders trong settings.json).
const COMMON_GAME_FOLDERS: Array[String] = [
	"C:/Games",
	"C:/GOG Games",
	"C:/Program Files (x86)/GOG Galaxy/Games",
]

# File exe có tên khớp các mẫu này không phải game (bộ cài, gỡ cài, thư viện phụ...).
const EXCLUDED_EXE_PATTERNS: Array[String] = [
	"unins*",
	"*uninstall*",
	"setup*",
	"install*",
	"vcredist*",
	"vc_redist*",
	"dxsetup*",
	"dxwebsetup*",
	"*crashhandler*",
	"*crashreport*",
	"*redist*",
	"*updater*",
	"*launcherhelper*",
	"ue4prereq*",
	"dotnet*",
	"oalinst*",
	"physx*",
]
# Shortcut có tên chứa các từ này không phải game.
const EXCLUDED_SHORTCUT_WORDS: Array[String] = [
	"uninstall",
	"readme",
	"manual",
	"help",
	"website",
	"support",
	"license",
	"documentation",
]
# Shortcut trỏ vào các nơi này là ứng dụng hệ thống / văn phòng, không phải game.
const EXCLUDED_TARGET_PARTS: Array[String] = [
	"/windows/", "/microsoft", "/windowsapps/", "/common files/"
]

# Đường dẫn chứa các từ này nhiều khả năng là game / giả lập: được xếp lên đầu danh sách.
const GAME_HINTS: Array[String] = [
	"game",
	"steam",
	"gog",
	"epic",
	"riot",
	"ubisoft",
	"/ea ",
	"origin",
	"rockstar",
	"blizzard",
	"battle.net",
	"emulator",
	"duckstation",
	"pcsx2",
	"retroarch",
	"dolphin",
	"ppsspp",
]

const MAX_SCAN_DEPTH: int = 3  # tìm exe sâu tối đa 3 cấp trong mỗi thư mục game
const MAX_FILES_PER_GAME: int = 2000  # chặn trường hợp thư mục khổng lồ

# Lệnh PowerShell đọc mọi shortcut, trả về JSON (UTF-8 để giữ đúng tên tiếng Việt).
const SHORTCUT_SCRIPT: String = """
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$shell = New-Object -ComObject WScript.Shell
$dirs = @(
  [Environment]::GetFolderPath('Desktop'),
  [Environment]::GetFolderPath('CommonDesktopDirectory'),
  [Environment]::GetFolderPath('StartMenu'),
  [Environment]::GetFolderPath('CommonStartMenu')
)
$epoch = [datetime]'1970-01-01'
$items = foreach ($d in $dirs) {
  if ($d -and (Test-Path -LiteralPath $d)) {
    Get-ChildItem -LiteralPath $d -Filter *.lnk -Recurse -File | ForEach-Object {
      $s = $shell.CreateShortcut($_.FullName)
      if ($s.TargetPath -like '*.exe') {
        [pscustomobject]@{
          name = $_.BaseName
          target = $s.TargetPath
          args = $s.Arguments
          working_dir = $s.WorkingDirectory
          created = [int64](($_.CreationTimeUtc - $epoch).TotalSeconds)
        }
      }
    }
  }
}
ConvertTo-Json -InputObject @($items) -Compress
"""

var is_searching: bool = false
var _task: int = -1


# Bắt đầu tìm ở nền. since_unix > 0: chỉ lấy shortcut tạo sau mốc đó và bỏ qua quét thư mục.
func search(since_unix: int = 0) -> void:
	if is_searching:
		return
	is_searching = true
	# Chuẩn bị dữ liệu ở luồng chính (luồng phụ không được đọc autoload khác).
	var known_targets: Dictionary = {}
	for game: Dictionary in Library.games:
		var launch_info: Dictionary = game.get("launch", {})
		known_targets[_normalize(str(launch_info.get("target", "")))] = true
	var folders: Array[String] = []
	for folder: Variant in Settings.data.get("scan_folders", []):
		folders.append(str(folder).replace("\\", "/"))
	for folder: String in COMMON_GAME_FOLDERS:
		if not folders.has(folder):
			folders.append(folder)
	_task = WorkerThreadPool.add_task(_search_in_thread.bind(since_unix, known_targets, folders))


# --- Chạy trong luồng phụ ----------------------------------------------------------


# Thứ tự kết quả: shortcut "giống game" → game trong thư mục quét → các shortcut còn lại.
# Trong mỗi nhóm shortcut, mới tạo xếp trước.
func _search_in_thread(since_unix: int, known_targets: Dictionary, folders: Array[String]) -> void:
	var seen: Dictionary = known_targets.duplicate()
	var likely_shortcuts: Array = []
	var other_shortcuts: Array = []
	var folder_games: Array = []

	var shortcuts: Array = _read_shortcuts()
	shortcuts.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return a["created"] > b["created"]
	)
	for item: Dictionary in shortcuts:
		if since_unix > 0 and item["created"] < since_unix:
			continue
		var key: String = _normalize(item["target"])
		if seen.has(key) or not _is_game_shortcut(item):
			continue
		seen[key] = true
		if _looks_like_game(item["target"]):
			likely_shortcuts.append(item)
		else:
			other_shortcuts.append(item)

	if since_unix == 0:
		for folder: String in folders:
			for item: Dictionary in _scan_folder(folder):
				var key: String = _normalize(item["target"])
				if not seen.has(key):
					seen[key] = true
					folder_games.append(item)

	call_deferred("_on_search_done", likely_shortcuts + folder_games + other_shortcuts)


func _looks_like_game(target: String) -> bool:
	var lower: String = _normalize(target)
	for hint: String in GAME_HINTS:
		if lower.contains(hint):
			return true
	return false


func _read_shortcuts() -> Array:
	# -EncodedCommand nhận script dạng base64 của UTF-16LE: tránh mọi rắc rối với dấu nháy.
	var encoded: String = Marshalls.raw_to_base64(SHORTCUT_SCRIPT.to_utf16_buffer())
	var output: Array = []
	var exit_code: int = OS.execute(
		"powershell.exe", ["-NoProfile", "-NonInteractive", "-EncodedCommand", encoded], output
	)
	var text: String = "".join(PackedStringArray(output)).strip_edges()
	var parsed: Variant = JSON.parse_string(text)
	if exit_code != 0 or not parsed is Array:
		push_warning(
			"GameFinder: không đọc được shortcut (mã %d): %s" % [exit_code, text.left(300)]
		)
		return []
	var items: Array = []
	for raw: Variant in parsed:
		if not raw is Dictionary:
			continue
		var target: String = str(raw.get("target", "")).replace("\\", "/")
		if target == "" or not FileAccess.file_exists(target):
			continue
		var args_text: String = str(raw.get("args", "")).strip_edges()
		(
			items
			. append(
				{
					"title": str(raw.get("name", target.get_file().get_basename())),
					"target": target,
					"args": [] if args_text == "" else _split_args(args_text),
					"working_dir": str(raw.get("working_dir", "")).replace("\\", "/"),
					"source": "shortcut",
					"created": int(raw.get("created", 0)),
				}
			)
		)
	return items


func _is_game_shortcut(item: Dictionary) -> bool:
	var name_lower: String = str(item["title"]).to_lower()
	for word: String in EXCLUDED_SHORTCUT_WORDS:
		if name_lower.contains(word):
			return false
	var target_lower: String = _normalize(item["target"])
	for part: String in EXCLUDED_TARGET_PARTS:
		if target_lower.contains(part):
			return false
	return not _is_excluded_exe(target_lower.get_file())


# Mỗi thư mục con trực tiếp của "folder" là một game; chọn exe tốt nhất trong đó.
func _scan_folder(folder: String) -> Array:
	var results: Array = []
	var dir := DirAccess.open(folder)
	if dir == null:
		return results
	for game_dir_name: String in dir.get_directories():
		var game_dir: String = folder.path_join(game_dir_name)
		var exes: Array[String] = []
		_collect_exes(game_dir, 0, exes)
		var best: String = _pick_best_exe(game_dir_name, exes)
		if best != "":
			(
				results
				. append(
					{
						"title": game_dir_name,
						"target": best,
						"args": [],
						"working_dir": "",
						"source": "folder",
						"created": 0,
					}
				)
			)
	return results


func _collect_exes(path: String, depth: int, out: Array[String]) -> void:
	if depth > MAX_SCAN_DEPTH or out.size() >= MAX_FILES_PER_GAME:
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name: String in dir.get_files():
		if (
			file_name.get_extension().to_lower() == "exe"
			and not _is_excluded_exe(file_name.to_lower())
		):
			out.append(path.path_join(file_name))
	for sub_dir: String in dir.get_directories():
		_collect_exes(path.path_join(sub_dir), depth + 1, out)


# Ưu tiên exe có tên giống tên thư mục game; nếu không có thì lấy exe nặng nhất
# (exe của game thường nặng hơn các tiện ích đi kèm). Exe nằm nông được cộng điểm.
func _pick_best_exe(game_name: String, exes: Array[String]) -> String:
	var wanted: String = _letters_only(game_name)
	var best: String = ""
	var best_score: float = -1.0
	for exe: String in exes:
		var stem: String = _letters_only(exe.get_file().get_basename())
		var score: float = 0.0
		if stem != "" and (wanted.contains(stem) or stem.contains(wanted)):
			score += 1000.0
		var file := FileAccess.open(exe, FileAccess.READ)
		if file != null:
			score += file.get_length() / 1048576.0  # cộng 1 điểm mỗi MB
		score -= exe.count("/") * 5.0
		if score > best_score:
			best_score = score
			best = exe
	return best


func _is_excluded_exe(file_name_lower: String) -> bool:
	for pattern: String in EXCLUDED_EXE_PATTERNS:
		if file_name_lower.match(pattern):
			return true
	return false


# Tách chuỗi tham số của shortcut thành mảng, giữ nguyên phần nằm trong ngoặc kép.
func _split_args(text: String) -> Array:
	var args: Array = []
	var current: String = ""
	var in_quotes: bool = false
	for character: String in text:
		if character == '"':
			in_quotes = not in_quotes
		elif character == " " and not in_quotes:
			if current != "":
				args.append(current)
				current = ""
		else:
			current += character
	if current != "":
		args.append(current)
	return args


func _normalize(path: String) -> String:
	return path.replace("\\", "/").to_lower()


func _letters_only(text: String) -> String:
	var result: String = ""
	for character: String in text.to_lower():
		if (character >= "a" and character <= "z") or (character >= "0" and character <= "9"):
			result += character
	return result


# --- Quay về luồng chính ---------------------------------------------------------


func _on_search_done(results: Array) -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	is_searching = false
	search_finished.emit(results)


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
