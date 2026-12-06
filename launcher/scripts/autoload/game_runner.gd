# GameRunner — autoload chạy game và theo dõi đến khi game thoát (CLAUDE.md mục 5.5).
#
# Game là một file .exe: chạy qua PowerShell Start-Process để đặt được thư mục làm việc
# và lấy PID, rồi cứ POLL_INTERVAL giây hỏi tasklist xem tiến trình còn sống không.
#
# Gọi PowerShell mất khoảng nửa giây đến một giây, nên chạy trong luồng phụ
# để giao diện không bị đứng.
#
# Tổ hợp Home (home_combo): đang chơi mà GIỮ Select + Start trên tay cầm khoảng 1 giây thì
# launcher hiện lại (dùng khi game treo, hoặc launcher không nhận ra game đã thoát).
# Home khi đó hiện hộp thoại "Resume Game / Close Game" (xem scenes/home/game_overlay).
# Đọc tay cầm cả khi cửa sổ launcher không được focus nhờ cài đặt
# input_devices/joypads/ignore_joypad_on_unfocused_application = false (mặc định của Godot).
#
# Signal:
#   game_started(game_id)          game đã chạy, launcher thu nhỏ
#   game_exited(game_id)           game đã thoát, launcher hiện lại
#   launch_failed(game_id, message) không chạy được, message là câu thông báo thân thiện (tiếng Anh)
#   home_requested(game_id)        người dùng giữ Select + Start khi đang chơi, launcher đã hiện lại
extends Node

signal game_started(game_id: String)
signal game_exited(game_id: String)
signal launch_failed(game_id: String, message: String)
signal home_requested(game_id: String)

const POLL_INTERVAL: float = 2.0
# Với wait_process: chờ tối đa chừng này mili giây để tiến trình thật của game xuất hiện.
const WAIT_PROCESS_GRACE_MSEC: int = 30000
# Giữ Select + Start chừng này giây thì kích hoạt home_combo.
const HOME_COMBO_HOLD: float = 0.8
# Khi đang chơi game, launcher chỉ cần vài khung hình mỗi giây (để đọc tay cầm cho home_combo).
const GAME_MODE_MAX_FPS: int = 15

# Đoạn PowerShell khai báo vài hàm của user32.dll (Windows API) và hàm Focus-Window
# để đưa một cửa sổ lên trước. Windows thường CHẶN chương trình chạy nền tự giành focus,
# nên thử lần lượt 2 cách: AttachThreadInput, rồi giả lập bấm phím Alt nếu vẫn chưa được.
const FOCUS_SCRIPT: String = """
Add-Type -Namespace RetroDisc -Name User32 -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
[DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool f);
[DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
[DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
'@
function Focus-Window([IntPtr]$h) {
  $u = [RetroDisc.User32]
  if ($u::IsIconic($h)) { $u::ShowWindow($h, 9) | Out-Null }
  $fg = $u::GetForegroundWindow()
  $me = $u::GetCurrentThreadId()
  $other = $u::GetWindowThreadProcessId($fg, [IntPtr]::Zero)
  $u::AttachThreadInput($me, $other, $true) | Out-Null
  $u::BringWindowToTop($h) | Out-Null
  $u::SetForegroundWindow($h) | Out-Null
  $u::AttachThreadInput($me, $other, $false) | Out-Null
  if ($u::GetForegroundWindow() -ne $h) {
    $u::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
    $u::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    $u::SetForegroundWindow($h) | Out-Null
  }
}
"""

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
var _combo_held: float = 0.0
var _combo_fired: bool = false
var _close_task: int = -1
var _window_tasks: Array[int] = []


func _ready() -> void:
	# Timer tạo bằng code: chỉ là bộ đếm giờ nội bộ của autoload, không có giao diện.
	_poll_timer = Timer.new()
	_poll_timer.wait_time = POLL_INTERVAL
	_poll_timer.timeout.connect(_on_poll_timer)
	add_child(_poll_timer)


# _process chạy mỗi khung hình (kể cả khi launcher đang thu nhỏ): chỉ để bắt home_combo.
func _process(delta: float) -> void:
	if not is_game_running or not _is_home_combo_pressed():
		_combo_held = 0.0
		_combo_fired = false
		return
	_combo_held += delta
	if _combo_held >= HOME_COMBO_HOLD and not _combo_fired:
		_combo_fired = true  # giữ tiếp cũng không kích hoạt lại, phải thả ra rồi giữ lại
		return_to_launcher()


# Có tay cầm nào đang giữ cùng lúc Select (Back/View/Share) và Start (Menu/Options) không?
func _is_home_combo_pressed() -> bool:
	for device: int in Input.get_connected_joypads():
		if (
			Input.is_joy_button_pressed(device, JOY_BUTTON_BACK)
			and Input.is_joy_button_pressed(device, JOY_BUTTON_START)
		):
			return true
	return false


func launch(game: Dictionary) -> void:
	var game_id: String = str(game.get("id", ""))
	if is_game_running or is_launching:
		launch_failed.emit(game_id, "Another game is already running")
		return

	var launch_info: Dictionary = game.get("launch", {})
	var kind: String = str(launch_info.get("kind", "exe"))
	var target: String = str(launch_info.get("target", ""))

	if kind != "exe":
		# Entry cũ không trỏ tới file .exe (launcher chỉ chạy file .exe).
		launch_failed.emit(
			game_id, "This entry is not an .exe file. Remove it and add the game's .exe file."
		)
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


# --- home_combo: hiện launcher khi game vẫn đang chạy --------------------------------


# Hiện lại launcher mà KHÔNG dừng game. Home sẽ hỏi Resume Game / Close Game.
func return_to_launcher() -> void:
	if not is_game_running:
		return
	_show_launcher_window()
	home_requested.emit(current_game_id)


# Thu nhỏ launcher lại và đưa cửa sổ game lên trước.
func resume_game() -> void:
	if not is_game_running:
		return
	_enter_game_mode()
	var script: String = (
		FOCUS_SCRIPT
		+ (
			"$ids = @(%d)\n" % _pid
			+ "$name = %s\n" % WindowsShell.quote(_wait_process.get_basename())
			+ "if ($name) { $ids += @(Get-Process -Name $name -ErrorAction SilentlyContinue).Id }\n"
			+ "$p = Get-Process -Id $ids -ErrorAction SilentlyContinue |"
			+ " Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1\n"
			+ "if ($p) { Focus-Window $p.MainWindowHandle }\n"
		)
	)
	_run_window_script(script)


# Đóng hẳn game (giống "End task" trong Task Manager): tiến trình bị dừng ngay,
# phần chưa lưu trong game sẽ mất. KHÔNG xóa file nào của game.
func close_game() -> void:
	if not is_game_running or _close_task != -1:
		return
	_close_task = WorkerThreadPool.add_task(_close_in_thread.bind(_pid, _wait_process))


func _close_in_thread(pid: int, wait_process: String) -> void:
	# /T: dừng cả các tiến trình con, /F: dừng ngay không chờ game hỏi lại.
	OS.execute("taskkill.exe", ["/PID", str(pid), "/T", "/F"], [], true)
	if wait_process != "":
		OS.execute("taskkill.exe", ["/IM", wait_process, "/T", "/F"], [], true)
	call_deferred("_on_close_done")


func _on_close_done() -> void:
	WorkerThreadPool.wait_for_task_completion(_close_task)
	_close_task = -1
	if is_game_running:
		_finish_game()


# --- Thu nhỏ / khôi phục launcher ---------------------------------------------------


func _enter_game_mode() -> void:
	var window: Window = get_window()
	if window.mode != Window.MODE_MINIMIZED:
		_window_mode_before = window.mode
	window.mode = Window.MODE_MINIMIZED
	OS.low_processor_usage_mode = true  # chỉ vẽ lại khi cần, gần như không tốn CPU/GPU
	Engine.max_fps = GAME_MODE_MAX_FPS


func _exit_game_mode() -> void:
	_show_launcher_window()


func _show_launcher_window() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0  # 0 = không giới hạn (theo V-Sync)
	var window: Window = get_window()
	window.mode = _window_mode_before
	window.grab_focus()
	# Windows có thể chặn launcher tự lên trước (vì người dùng đang ở cửa sổ game),
	# nên nhờ thêm PowerShell đưa cửa sổ launcher lên trước.
	var hwnd: int = DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	_run_window_script(FOCUS_SCRIPT + "Focus-Window ([IntPtr]%d)\n" % hwnd)


func _run_window_script(script: String) -> void:
	var task_id: int = WorkerThreadPool.add_task(WindowsShell.run_powershell.bind(script))
	_window_tasks.append(task_id)
	_clean_window_tasks.call_deferred()


# Dọn các tác vụ đã chạy xong (WorkerThreadPool yêu cầu gọi wait_for_task_completion).
func _clean_window_tasks() -> void:
	for task_id: int in _window_tasks.duplicate():
		if WorkerThreadPool.is_task_completed(task_id):
			WorkerThreadPool.wait_for_task_completion(task_id)
			_window_tasks.erase(task_id)
	if not _window_tasks.is_empty():
		get_tree().create_timer(0.5).timeout.connect(_clean_window_tasks)


func _exit_tree() -> void:
	for task_id: int in [_launch_task, _poll_task, _close_task] + _window_tasks:
		if task_id != -1:
			WorkerThreadPool.wait_for_task_completion(task_id)
