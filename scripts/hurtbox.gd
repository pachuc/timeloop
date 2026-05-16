class_name Hurtbox
extends Area3D

signal damage_taken(amount: int)
signal died

@export var max_hp: int = 100

var current_hp: int
var _debug_mesh: MeshInstance3D

func _ready() -> void:
	current_hp = max_hp
	_debug_mesh = get_node_or_null("DebugMesh")
	if _debug_mesh:
		_debug_mesh.add_to_group("hurtbox_debug")
		_debug_mesh.visible = false

func take_damage(amount: int) -> void:
	current_hp -= amount
	damage_taken.emit(amount)
	print(get_parent().name, " took ", amount, " damage. HP: ", current_hp, "/", max_hp)

	if current_hp <= 0:
		current_hp = 0
		died.emit()
