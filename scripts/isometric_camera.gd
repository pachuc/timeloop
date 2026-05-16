extends Camera3D
## Isometric camera that follows the player

@export var follow_speed: float = 8.0
@export var zoom_speed: float = 2.0
@export var min_zoom: float = 5.0
@export var max_zoom: float = 30.0
@export var offset: Vector3 = Vector3(10, 10, 10)

var _target_zoom: float
var _player: Node3D

func _ready() -> void:
	_target_zoom = size
	# Find the player in the scene
	await get_tree().process_frame
	_player = get_tree().get_first_node_in_group("player")
	if not _player:
		_player = get_parent().get_node_or_null("Player")

func _process(delta: float) -> void:
	_handle_follow(delta)
	_handle_zoom(delta)

func _handle_follow(delta: float) -> void:
	if not _player:
		return

	var target_pos := _player.global_position + offset
	global_position = global_position.lerp(target_pos, follow_speed * delta)

func _handle_zoom(delta: float) -> void:
	if Input.is_action_just_pressed("ui_page_up"):
		_target_zoom = clamp(_target_zoom - zoom_speed, min_zoom, max_zoom)
	if Input.is_action_just_pressed("ui_page_down"):
		_target_zoom = clamp(_target_zoom + zoom_speed, min_zoom, max_zoom)

	size = lerp(size, _target_zoom, 5.0 * delta)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_zoom = clamp(_target_zoom - zoom_speed * 0.5, min_zoom, max_zoom)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_zoom = clamp(_target_zoom + zoom_speed * 0.5, min_zoom, max_zoom)
