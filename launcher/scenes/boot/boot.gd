# Boot — màn hình khởi động: logo + tên launcher + âm thanh, rồi chuyển sang Home.
#
# Trong lúc logo hiện, scene Home được nạp SẴN trong luồng phụ
# (ResourceLoader.load_threaded_request), nên chuyển sang Home gần như tức thì.
# Bấm A / Enter / Esc / click chuột để bỏ qua (vẫn phải chờ Home nạp xong).
#
# Ghi chú cho người quen Python:
# - Tween = "hoạt cảnh" đổi dần một thuộc tính theo thời gian (ví dụ độ trong suốt 0 → 1).
#   create_tween() tạo một chuỗi bước chạy lần lượt; set_parallel() cho các bước chạy cùng lúc.
# - change_scene_to_packed() thay toàn bộ màn hình hiện tại bằng scene khác
#   (scene Boot bị giải phóng, Home trở thành scene chính).
extends Control

const HOME_SCENE: String = "res://scenes/home/home.tscn"
const MIN_SHOW_TIME: float = 2.2  # giây logo hiện tối thiểu nếu người dùng không bỏ qua
const FADE_OUT_TIME: float = 0.35

var _elapsed: float = 0.0
var _skip_requested: bool = false
var _leaving: bool = false

@onready var _logo: TextureRect = $Center/VBox/Logo
@onready var _wordmark: Label = $Center/VBox/Wordmark
@onready var _tagline: Label = $Center/VBox/Tagline
@onready var _fader: ColorRect = $Fader


func _ready() -> void:
	ResourceLoader.load_threaded_request(HOME_SCENE)
	Sfx.play("boot")
	for node: CanvasItem in [_logo, _wordmark, _tagline]:
		node.modulate.a = 0.0
	var tween: Tween = create_tween().set_parallel()
	tween.tween_property(_logo, "modulate:a", 1.0, 0.6)
	tween.tween_property(_wordmark, "modulate:a", 1.0, 0.6).set_delay(0.35)
	tween.tween_property(_tagline, "modulate:a", 1.0, 0.6).set_delay(0.6)


func _process(delta: float) -> void:
	_elapsed += delta
	if _leaving:
		return
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
		HOME_SCENE
	)
	if (
		status == ResourceLoader.THREAD_LOAD_FAILED
		or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
	):
		push_warning("Boot: không nạp sẵn được Home, nạp lại theo cách thường")
		_leaving = true
		get_tree().change_scene_to_file(HOME_SCENE)
		return
	if (
		status == ResourceLoader.THREAD_LOAD_LOADED
		and (_skip_requested or _elapsed >= MIN_SHOW_TIME)
	):
		_go_home()


func _unhandled_input(event: InputEvent) -> void:
	var clicked: bool = event is InputEventMouseButton and event.is_pressed()
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel") or clicked:
		_skip_requested = true
		get_viewport().set_input_as_handled()


func _go_home() -> void:
	_leaving = true
	var home: PackedScene = ResourceLoader.load_threaded_get(HOME_SCENE)
	var tween: Tween = create_tween()
	tween.tween_property(_fader, "color:a", 1.0, FADE_OUT_TIME)
	# Chờ tween chạy xong rồi mới đổi scene. "await" giống await trong asyncio:
	# hàm tạm dừng ở đây, Godot vẫn vẽ tiếp, khi tween phát signal "finished" thì chạy tiếp.
	await tween.finished
	get_tree().change_scene_to_packed(home)
