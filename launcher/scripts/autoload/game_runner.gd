# GameRunner — autoload chạy game và theo dõi đến khi game thoát (CLAUDE.md mục 5.5).
#
# kind "exe": chạy qua PowerShell Start-Process để đặt được thư mục làm việc và lấy PID,
#             rồi cứ POLL_INTERVAL giây hỏi tasklist xem tiến trình còn sống không.
# kind "uri": mở bằng OS.shell_open (ví dụ steam://rungameid/...). Không theo dõi được.
#
# Gọi PowerShell mất khoảng nửa giây đến một giây, nên chạy trong luồng phụ
# để giao diện không bị đứng.
#
# Signal:
#   game_started(game_id)          game đã chạy, launcher thu nhỏ
#   game_exited(game_id)           game đã thoát, launcher hiện lại
#   launch_failed(game_id, message) không chạy được, message là câu thông báo thân thiện (tiếng Anh)
extends Node

signal game_started(game_id: String)
signal game_exited(game_id: String)
signal launch_failed(game_id: String, message: String)

const POLL_INTERVAL: float = 2.0
# Với wait_process: chờ tối đa chừng này mili giây để tiến trình thật của game xuất hiện.
const WAIT_PROCESS_GRACE_MSEC: int = 30000

var is_game_running: bool = false
var is_launching: bool = false
var current_game_id: String = ""

var _pid: int = 0
var _wait_process: String = ""
var _started_msec: int = 0
var _seen_wait_process: bool = false
var _launch_task: int = -1
var _poll_task: int = -1
var _window_mode_before: Window.Mode = Window.MODE_WINDOWED
var _poll_timer: Timer


func _ready() -> void:
	# Timer tạo bằng code: chỉ là bộ đếm giờ nội bộ của autoload, không có giao diện.
	_poll_timer = Timer.new()
	_poll_timer.wait_time = POLL_INTERVAL
	_poll_timer.timeout.connect(_on_poll_timer)
	add_child(_poll_timer)


func launch(game: Dictionary) -> void:
	var game_id: String = str(game.get("id", ""))
	if is_game_running or is_launching:
		launch_failed.emit(game_id, "Another game is already running")
		return

	var launch_info: Dictionary = game.get("launch", {})
	var kind: String = str(launch_info.get("kind", "exe"))
	var target: String = str(launch_info.get("target", ""))

	if kind == "uri":
		if OS.shell_open(target) != OK:
			launch_failed.emit(game_id, "Could not open %s" % target)
			return
		Library.mark_played(game_id)
		return
	if kind != "exe":
		launch_failed.emit(game_id, 'Unknown launch type "%s"' % kind)
		return
	if not FileAccess.file_exists(target):
		launch_failed.emit(game_id, "Game file not found: %s" % target)
		return

	var working_dir: String = str(launch_info.get("working_dir", ""))
	if working_dir == "":
		working_dir = target.get_base_dir()  # mặc định: thư mục chứa file .exe
	var args: Array = launch_info.get("args", [])

	is_launching = true
	current_game_id = game_id
	_wait_process = str(launch_info.get("wait_process", ""))
	var command: String = _build_start_command(target, working_dir, args)
	_launch_task = WorkerThreadPool.add_task(_launch_in_thread.bind(command))


# --- Khởi chạy -------------------------------------------------------------------


# Tạo lệnh PowerShell, ví dụ:
#   (Start-Process -FilePath 'C:\Games\X\x.exe' -WorkingDirectory 'C:\Games\X' -PassThru).Id
func _build_start_command(target: String, working_dir: String, args: Array) -> String:
	var command: String = (
		"(Start-Process -FilePath %s -WorkingDirectory %s -PassThru"
		% [_ps_quote(target.replace("/", "\\")), _ps_quote(working_dir.replace("/", "\\"))]
	)
	if not args.is_empty():
		var parts := PackedStringArray()
		for arg: Variant in args:
			var text: String = str(arg)
			if text.contains(" "):
				text = '"%s"' % text  # tham số có dấu cách phải bọc ngoặc kép
			parts.append(_ps_quote(text))
		command += " -ArgumentList " + ",".join(parts)
	return command + ").Id"


# Bọc chuỗi bằng nháy đơn cho PowerShell (nháy đơn bên trong được nhân đôi).
func _ps_quote(text: String) -> String:
	return "'%s'" % text.replace("'", "''")


func _launch_in_thread(command: String) -> void:
	var output: Array = []
	# OS.execute chặn đến khi PowerShell chạy xong (vì vậy mới để trong luồng phụ).
	# Tham số thứ 4 = true: gộp cả thông báo lỗi (stderr) vào output.
	var exit_code: int = OS.execute(
		"powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", command], output, true
	)
	call_deferred("_on_launch_result", exit_code, "".join(PackedStringArray(output)))


func _on_launch_result(exit_code: int, text: String) -> void:
	WorkerThreadPool.wait_for_task_completion(_launch_task)
	_launch_task = -1
	is_launching = false

	var pid_text: String = text.strip_edges()
	if exit_code != 0 or not pid_text.is_valid_int():
		push_warning("GameRunner: không chạy được game (mã %d): %s" % [exit_code, text])
		var message: String = "Could not start the game"
		if text.to_lower().contains("elevation"):
			message = (
				"This game needs administrator rights. "
				+ "Set it to run as administrator or start the launcher as administrator."
			)
		var failed_id: String = current_game_id
		current_game_id = ""
		launch_failed.emit(failed_id, message)
		return

	_pid = pid_text.to_int()
	_started_msec = Time.get_ticks_msec()
	_seen_wait_process = false
	is_game_running = true
	_enter_game_mode()
	game_started.emit(current_game_id)
	Library.mark_played(current_game_id)
	_poll_timer.start()


# --- Theo dõi tiến trình -----------------------------------------------------------


func _on_poll_timer() -> void:
	if _poll_task != -1:
		return  # lần kiểm tra trước chưa xong
	_poll_task = WorkerThreadPool.add_task(_poll_in_thread.bind(_pid, _wait_process))


func _poll_in_thread(pid: int, wait_process: String) -> void:
	# Trong kết quả CSV của tasklist, PID nằm trong ngoặc kép: "game.exe","1234",...
	var pid_alive: bool = _tasklist_contains(["/FI", "PID eq %d" % pid], '"%d"' % pid)
	var wait_alive: bool = false
	if wait_process != "":
		wait_alive = _tasklist_contains(["/FI", "IMAGENAME eq %s" % wait_process], wait_process)
	call_deferred("_on_poll_result", pid_alive, wait_alive)


func _tasklist_contains(filter: Array, needle: String) -> bool:
	var output: Array = []
	OS.execute("tasklist.exe", filter + ["/NH", "/FO", "CSV"], output, true)
	return "".join(PackedStringArray(output)).to_lower().contains(needle.to_lower())


func _on_poll_result(pid_alive: bool, wait_alive: bool) -> void:
	WorkerThreadPool.wait_for_task_completion(_poll_task)
	_poll_task = -1
	if not is_game_running:
		return
	if wait_alive:
		_seen_wait_process = true
	var still_running: bool = pid_alive or wait_alive
	# Exe chính có thể chỉ là trình khởi chạy: chờ tiến trình thật xuất hiện một lúc.
	var in_grace: bool = Time.get_ticks_msec() - _started_msec < WAIT_PROCESS_GRACE_MSEC
	if _wait_process != "" and not _seen_wait_process and in_grace:
		still_running = true
	if not still_running:
		_finish_game()


func _finish_game() -> void:
	_poll_timer.stop()
	is_game_running = false
	var finished_id: String = current_game_id
	current_game_id = ""
	_exit_game_mode()
	var played_seconds: int = (Time.get_ticks_msec() - _started_msec) / 1000
	Library.add_play_time(finished_id, played_seconds)
	game_exited.emit(finished_id)


# --- Thu nhỏ / khôi phục launcher ---------------------------------------------------


func _enter_game_mode() -> void:
	var window: Window = get_window()
	_window_mode_before = window.mode
	window.mode = Window.MODE_MINIMIZED
	OS.low_processor_usage_mode = true  # chỉ vẽ lại khi cần, gần như không tốn CPU/GPU


func _exit_game_mode() -> void:
	OS.low_processor_usage_mode = false
	var window: Window = get_window()
	window.mode = _window_mode_before
	window.grab_focus()  # đưa cửa sổ launcher lên trước và nhận bàn phím / chuột


func _exit_tree() -> void:
	for task_id: int in [_launch_task, _poll_task]:
		if task_id != -1:
			WorkerThreadPool.wait_for_task_completion(task_id)
