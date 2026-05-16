extends Node

var hitbox_visible: bool = false
var hurtbox_visible: bool = false

func _ready() -> void:
	# Start with debug visuals off
	_update_visibility()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_hitboxes"):
		hitbox_visible = not hitbox_visible
		hurtbox_visible = not hurtbox_visible
		_update_visibility()
		print("Debug visuals: ", "ON" if hitbox_visible else "OFF")

func _update_visibility() -> void:
	# Toggle all hitbox debug meshes
	for node in get_tree().get_nodes_in_group("hitbox_debug"):
		if node is Node3D:
			node.visible = hitbox_visible

	# Toggle all hurtbox debug meshes
	for node in get_tree().get_nodes_in_group("hurtbox_debug"):
		if node is Node3D:
			node.visible = hurtbox_visible

func set_debug_visible(visible: bool) -> void:
	hitbox_visible = visible
	hurtbox_visible = visible
	_update_visibility()
