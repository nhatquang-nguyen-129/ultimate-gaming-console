# AutoStart — autoload bật / tắt "Start with Windows" (CLAUDE.md mục 5.6).
#
# Windows tự chạy các chương trình ghi trong khóa registry của người dùng hiện tại:
#   HKCU\Software\Microsoft\Windows\CurrentVersion\Run
# Ta thêm (hoặc xóa) một giá trị tên "RetroDisc" chứa lệnh chạy launcher.
# Chỉ đụng tới đúng giá trị này, không cần quyền Admin.
#
# Trạng thái thật nằm trong registry (không lưu trong settings.json), nên lúc mở launcher
# ta đọc lại registry trong luồng phụ. Trong lúc đọc / ghi, is_busy = true.
#
# Lệnh được ghi vào registry:
#   - Bản đã export (.exe): "C:\...\RetroDisc.exe"
#   - Chạy từ source khi phát triển: "C:\...\Godot.exe" --path "C:\...\launcher"
#
# Signal:
#   changed(enabled, message)  đọc / ghi xong; message rỗng nếu không có gì cần báo
extends Node

signal changed(enabled: bool, message: String)

const RUN_KEY: String = "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run"
const VALUE_NAME: String = "RetroDisc"

var enabled: bool = false
var is_busy: bool = false

var _task: int = -1


func _ready() -> void:
	_start_task(_read_in_thread)


# Bật / tắt khởi động cùng Windows. Kết quả báo qua signal changed.
func set_enabled(on: bool) -> void:
	if is_busy:
		return
	_start_task(_write_in_thread.bind(on, launch_command()))


# Lệnh chạy launcher, có ngoặc kép bao quanh đường dẫn (đường dẫn có thể chứa dấu cách).
func launch_command() -> String:
	var exe: String = OS.get_executable_path().replace("/", "\\")
	# has_feature("template") = đang chạy bản đã export, không phải chạy qua Godot.
	if OS.has_feature("template"):
		return '"%s"' % exe
	var project_dir: String = ProjectSettings.globalize_path("res://").trim_suffix("/")
	return '"%s" --path "%s"' % [exe, project_dir.replace("/", "\\")]


func _start_task(callable: Callable) -> void:
	is_busy = true
	_task = WorkerThreadPool.add_task(callable)


# --- Chạy trong luồng phụ -------------------------------------------------------------


func _read_in_thread() -> void:
	var value: String = _read_value()
	# Launcher đã bị dời sang chỗ khác: cập nhật lại đường dẫn trong registry (chỉ với bản export).
	if value != "" and value != launch_command() and OS.has_feature("template"):
		_write_value(true, launch_command())
		value = _read_value()
	call_deferred("_on_task_done", value != "", "")  # lúc mở launcher: không cần báo gì


func _write_in_thread(on: bool, command: String) -> void:
	_write_value(on, command)
	var now_enabled: bool = _read_value() != ""
	var message: String = ""
	if now_enabled != on:
		message = "Could not change the Windows startup setting"
	elif on:
		message = "RetroDisc will start with Windows"
	else:
		message = "RetroDisc will no longer start with Windows"
	call_deferred("_on_task_done", now_enabled, message)


# Trả về lệnh đang ghi trong registry, rỗng nếu chưa bật.
func _read_value() -> String:
	var script: String = (
		"(Get-ItemProperty -Path %s -Name %s -ErrorAction SilentlyContinue).%s"
		% [WindowsShell.quote(RUN_KEY), WindowsShell.quote(VALUE_NAME), VALUE_NAME]
	)
	var result: Dictionary = WindowsShell.run_powershell(script)
	return str(result["output"]) if result["exit_code"] == 0 else ""


func _write_value(on: bool, command: String) -> void:
	var script: String
	if on:
		script = (
			"New-ItemProperty -Path %s -Name %s -Value %s -PropertyType String -Force | Out-Null"
			% [
				WindowsShell.quote(RUN_KEY),
				WindowsShell.quote(VALUE_NAME),
				WindowsShell.quote(command)
			]
		)
	else:
		script = (
			"Remove-ItemProperty -Path %s -Name %s -ErrorAction SilentlyContinue"
			% [WindowsShell.quote(RUN_KEY), WindowsShell.quote(VALUE_NAME)]
		)
	WindowsShell.run_powershell(script)


# --- Quay về luồng chính ----------------------------------------------------------------


func _on_task_done(now_enabled: bool, message: String) -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	is_busy = false
	enabled = now_enabled
	changed.emit(enabled, message)


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
