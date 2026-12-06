# GameOverlay — hộp thoại hiện khi người dùng giữ Select + Start (home_combo) lúc đang chơi.
#
# Game VẪN đang chạy phía sau. Hai lựa chọn:
#   Resume Game : thu nhỏ launcher, quay lại game (B / Esc cũng vậy)
#   Close Game  : bấm lần 1 đổi chữ thành "Press again to close the game", bấm lần 2 mới đóng
#                 (tránh bấm nhầm làm mất phần chơi chưa lưu). Đóng game KHÔNG xóa file nào.
#
# Hộp thoại tự đóng khi game thoát (GameRunner phát game_exited), kể cả khi game tự thoát.
# Các nút dùng HỆ THỐNG FOCUS có sẵn của Godot (lên/xuống để chọn, A để bấm).
class_name GameOverlay
extends Control

signal closed

const CONFIRM_TIME: float = 3.0  # giây chờ bấm lần 2 trước khi nút Close Game trở lại bình thường

var _confirming: bool = false

@onready var _heading: Label = $Center/Panel/VBox/Heading
@onready var _resume_button: Button = $Center/Panel/VBox/Buttons/ResumeButton
@onready var _close_game_button: Button = $Center/Panel/VBox/Buttons/CloseGameButton


func _ready() -> void:
	_resume_button.pressed.connect(_on_resume_pressed)
	_close_game_button.pressed.connect(_on_close_game_pressed)
	GameRunner.game_exited.connect(func(_id: String) -> void: _hide())


func open(title: String) -> void:
	_heading.text = "%s is still running" % title
	_reset_close_button()
	visible = true
	Sfx.play("notify")
	_resume_button.grab_focus()


func _on_resume_pressed() -> void:
	Sfx.play("select")
	_hide()
	GameRunner.resume_game()


func _on_close_game_pressed() -> void:
	if not _confirming:
		_confirming = true
		_close_game_button.text = "Press again to close the game"
		Sfx.play("move")
		# Hết thời gian mà chưa bấm lần 2 thì trả nút về như cũ.
		get_tree().create_timer(CONFIRM_TIME).timeout.connect(_on_confirm_timeout)
		return
	Sfx.play("select")
	_close_game_button.text = "Closing the game…"
	_close_game_button.disabled = true
	_resume_button.grab_focus()
	GameRunner.close_game()  # xong thì GameRunner phát game_exited và hộp thoại tự đóng


func _on_confirm_timeout() -> void:
	# Đang đóng game (nút đã bị tắt) thì giữ nguyên chữ "Closing the game…".
	if _confirming and not _close_game_button.disabled:
		_reset_close_button()


func _reset_close_button() -> void:
	_confirming = false
	_close_game_button.text = "Close Game"
	_close_game_button.disabled = false


func _hide() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	_on_resume_pressed()
