# DiscWatcher — autoload theo dõi ổ đĩa quang: đĩa vào, đĩa ra, mở khay (CLAUDE.md mục 5.3, 5.4).
#
# Cách hoạt động (tất cả việc chậm đều chạy trong luồng phụ):
#   - Mỗi POLL_INTERVAL giây kiểm tra nhanh từng ổ đĩa quang đã biết có đĩa chưa
#     (DirAccess.dir_exists_absolute("E:/"), không cần PowerShell).
#   - Chỉ khi có gì thay đổi (đĩa vào / ra, hoặc ký tự ổ mới xuất hiện như khi mount file .iso)
#     mới gọi PowerShell một lần để lấy danh sách ổ đĩa quang và tên đĩa (volume label).
#   - Đĩa vừa vào thì tìm luôn bộ cài trên đĩa: setup.exe hoặc dòng "open=" trong autorun.inf.
#
# Để thử không cần đĩa thật: chuột phải một file .iso → Mount. Windows coi nó là ổ đĩa quang.
#
# Signal:
#   drives_changed()                 danh sách ổ đĩa quang thay đổi (ví dụ lần đầu phát hiện xong)
#   disc_inserted(drive, label)      đĩa vào, drive dạng "E:"
#   disc_removed(drive)              đĩa ra
#
# Ghi chú cho người quen Python: luồng phụ ở đây giống concurrent.futures: giao việc cho
# WorkerThreadPool, xong việc thì call_deferred() gọi một hàm trên LUỒNG CHÍNH để cập nhật
# dữ liệu và phát signal (giao diện chỉ được động vào từ luồng chính).
extends Node

signal drives_changed
signal disc_inserted(drive: String, label: String)
signal disc_removed(drive: String)

const POLL_INTERVAL: float = 1.5

# Liệt kê mọi ổ đĩa với loại ổ, có đĩa chưa và tên đĩa. Xuất JSON UTF-8 (tên đĩa có thể có dấu).
const DRIVES_SCRIPT: String = """
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$items = foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
  $label = ''
  if ($d.IsReady) { $label = $d.VolumeLabel }
  [pscustomobject]@{
    name = $d.Name.Substring(0, 2)
    type = [string]$d.DriveType
    ready = [bool]$d.IsReady
    label = [string]$label
  }
}
ConvertTo-Json -InputObject @($items) -Compress
"""

# Mở khay một ổ ({DRIVE} = ký tự ổ, ví dụ E). [char]92 là ký tự gạch chéo ngược trong PowerShell.
#   - Ổ ảo (file .iso đang mount): gỡ mount bằng Dismount-DiskImage.
#   - Ổ thật: lệnh MCI "set door open" của winmm.dll (cách cổ điển, chạy trên mọi Windows).
#     Nếu MCI báo lỗi thì thử lệnh "Eject" của Windows Shell (như chuột phải ổ đĩa → Eject),
#     chờ vài giây vì lệnh này chạy bất đồng bộ, PowerShell thoát sớm thì lệnh bị hủy.
const EJECT_SCRIPT: String = """
$ErrorActionPreference = 'SilentlyContinue'
$volume = Get-Volume -DriveLetter {DRIVE}
if ($volume) {
  $image = Get-DiskImage -Volume $volume
  if ($image -and $image.ImagePath) {
    Dismount-DiskImage -ImagePath $image.ImagePath | Out-Null
    exit 0
  }
}
$signature = '[DllImport("winmm.dll", CharSet = CharSet.Unicode)] ' +
  'public static extern int mciSendStringW(string command, System.Text.StringBuilder ' +
  'result, int length, IntPtr callback);'
Add-Type -Namespace RetroDisc -Name Mci -MemberDefinition $signature
function Send-Mci([string]$command) {
  [RetroDisc.Mci]::mciSendStringW($command, $null, 0, [IntPtr]::Zero)
}
$code = Send-Mci 'open {DRIVE}: type cdaudio alias retrodisc_tray'
if ($code -eq 0) {
  $code = Send-Mci 'set retrodisc_tray door open'
  Send-Mci 'close retrodisc_tray' | Out-Null
}
if ($code -ne 0) {
  $computer = (New-Object -ComObject Shell.Application).Namespace(17)
  $computer.ParseName('{DRIVE}:' + [char]92).InvokeVerb('Eject')
  Start-Sleep -Seconds 3
}
"""

# Ổ đĩa quang đã biết, dạng ["E:", "F:"].
var drives: Array[String] = []
# Đĩa đang có trong ổ: drive -> {"label", "setup"} ("setup" = đường dẫn bộ cài, rỗng nếu không có).
var discs: Dictionary = {}
# Lần phát hiện ổ đầu tiên đã xong chưa (trước đó chưa biết máy có ổ đĩa quang hay không).
var is_ready: bool = false

var _task: int = -1
var _eject_task: int = -1
var _known_letters: String = ""
var _poll_timer: Timer


func _ready() -> void:
	# Timer tạo bằng code: chỉ là bộ đếm giờ nội bộ, không có giao diện.
	_poll_timer = Timer.new()
	_poll_timer.wait_time = POLL_INTERVAL
	_poll_timer.timeout.connect(_poll)
	add_child(_poll_timer)
	_poll_timer.start()
	_poll()


# Có đĩa nào trong ổ không.
func has_disc() -> bool:
	return not discs.is_empty()


# Ổ đầu tiên đang có đĩa, rỗng nếu không có.
func first_disc() -> String:
	for drive: String in drives:
		if discs.has(drive):
			return drive
	return ""


func disc_label(drive: String) -> String:
	var info: Dictionary = discs.get(drive, {})
	return str(info.get("label", ""))


func setup_path(drive: String) -> String:
	var info: Dictionary = discs.get(drive, {})
	return str(info.get("setup", ""))


# Mở khay đĩa. drive rỗng = ổ đang có đĩa, không có thì ổ đầu tiên.
# Với file .iso đang mount thì "Eject" sẽ gỡ mount.
func eject(drive: String = "") -> bool:
	if drive == "":
		drive = first_disc()
	if drive == "" and not drives.is_empty():
		drive = drives[0]
	if drive == "" or _eject_task != -1:
		return false
	_eject_task = WorkerThreadPool.add_task(_eject_in_thread.bind(drive))
	return true


# --- Poll ------------------------------------------------------------------------


func _poll() -> void:
	if _task != -1:
		return  # lần kiểm tra trước chưa xong (ổ đĩa đang quay có thể chậm)
	if GameRunner.is_game_running:
		return  # đang chơi game: không làm gì để đỡ tốn tài nguyên
	# Ký tự ổ hiện có (C, D, E...). Đổi = có ổ mới / ổ mất (ví dụ mount hoặc gỡ file .iso).
	var letters: String = ""
	for i in DirAccess.get_drive_count():
		letters += DirAccess.get_drive_name(i).left(1)
	var full_scan: bool = not is_ready or letters != _known_letters
	_known_letters = letters
	var overrides: Array = Settings.data.get("disc_drives", [])
	_task = WorkerThreadPool.add_task(
		_poll_in_thread.bind(full_scan, drives.duplicate(), discs.keys(), overrides.duplicate())
	)


# Chạy trong luồng phụ. Không đọc autoload khác ở đây, mọi dữ liệu cần thiết được truyền vào.
func _poll_in_thread(
	full_scan: bool, known_drives: Array, present_before: Array, overrides: Array
) -> void:
	if not full_scan:
		# Kiểm tra nhanh: có ổ nào đổi trạng thái không?
		var changed: bool = false
		for drive: String in known_drives:
			if DirAccess.dir_exists_absolute(drive + "/") != present_before.has(drive):
				changed = true
				break
		if not changed:
			call_deferred("_on_poll_done", false, [], {})
			return

	var all_drives: Array = _read_drives()
	var found_drives: Array = []
	var found_discs: Dictionary = {}
	var override_names: Array[String] = []
	for entry: Variant in overrides:
		override_names.append(str(entry).left(2).to_upper())
	for item: Dictionary in all_drives:
		var drive: String = str(item.get("name", "")).to_upper()
		var is_optical: bool = str(item.get("type", "")) == "CDRom"
		if not override_names.is_empty():
			is_optical = override_names.has(drive)
		if not is_optical:
			continue
		found_drives.append(drive)
		if item.get("ready", false):
			found_discs[drive] = {"label": str(item.get("label", "")), "setup": _find_setup(drive)}
	call_deferred("_on_poll_done", true, found_drives, found_discs)


func _read_drives() -> Array:
	# -EncodedCommand nhận script dạng base64 của UTF-16LE: tránh mọi rắc rối với dấu nháy.
	var encoded: String = Marshalls.raw_to_base64(DRIVES_SCRIPT.to_utf16_buffer())
	var output: Array = []
	var exit_code: int = OS.execute(
		"powershell.exe", ["-NoProfile", "-NonInteractive", "-EncodedCommand", encoded], output
	)
	var text: String = "".join(PackedStringArray(output)).strip_edges()
	var parsed: Variant = JSON.parse_string(text)
	if exit_code != 0 or not parsed is Array:
		push_warning("DiscWatcher: không đọc được danh sách ổ (mã %d): %s" % [exit_code, text])
		return []
	return parsed


# Tìm bộ cài trên đĩa: dòng "open=" trong autorun.inf, sau đó tới setup.exe / install.exe.
func _find_setup(drive: String) -> String:
	var root: String = drive + "/"
	var autorun: String = _find_file_nocase(root, "autorun.inf")
	if autorun != "":
		var file := FileAccess.open(autorun, FileAccess.READ)
		if file != null:
			for line: String in file.get_as_text().split("\n"):
				var clean: String = line.strip_edges()
				if clean.to_lower().begins_with("open="):
					# "open=setup.exe /auto" -> "setup.exe" (bỏ tham số phía sau)
					var command: String = clean.substr(5).strip_edges().replace("\\", "/")
					var exe: String = command.get_slice(" ", 0).trim_prefix("/")
					if exe.to_lower().ends_with(".exe") and FileAccess.file_exists(root + exe):
						return root + exe
	for setup_name: String in ["setup.exe", "install.exe", "autorun.exe"]:
		var path: String = _find_file_nocase(root, setup_name)
		if path != "":
			return path
	return ""


# Tìm file theo tên không phân biệt hoa thường (đĩa cũ hay ghi "SETUP.EXE").
func _find_file_nocase(folder: String, file_name: String) -> String:
	for entry: String in DirAccess.get_files_at(folder):
		if entry.to_lower() == file_name:
			return folder + entry
	return ""


func _eject_in_thread(drive: String) -> void:
	var script: String = EJECT_SCRIPT.replace("{DRIVE}", drive.left(1))
	var encoded: String = Marshalls.raw_to_base64(script.to_utf16_buffer())
	OS.execute("powershell.exe", ["-NoProfile", "-NonInteractive", "-EncodedCommand", encoded])
	call_deferred("_on_eject_done")


# --- Trở lại luồng chính --------------------------------------------------------------


func _on_poll_done(scanned: bool, found_drives: Array, found_discs: Dictionary) -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if not scanned:
		return
	var first_time: bool = not is_ready
	is_ready = true
	var before: Dictionary = discs
	discs = found_discs
	if first_time or found_drives != Array(drives):
		drives.assign(found_drives)  # assign: chép phần tử vào mảng có kiểu Array[String]
		drives_changed.emit()
	if first_time:
		return  # đĩa đã nằm sẵn trong ổ lúc mở launcher: không báo "đĩa vào"
	for drive: String in before:
		if not discs.has(drive):
			disc_removed.emit(drive)
	for drive: String in discs:
		if not before.has(drive):
			disc_inserted.emit(drive, disc_label(drive))


func _on_eject_done() -> void:
	WorkerThreadPool.wait_for_task_completion(_eject_task)
	_eject_task = -1
	_poll()  # kiểm tra lại ngay để giao diện cập nhật nhanh


func _exit_tree() -> void:
	for task_id: int in [_task, _eject_task]:
		if task_id != -1:
			WorkerThreadPool.wait_for_task_completion(task_id)
