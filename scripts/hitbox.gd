class_name Hitbox
extends Area3D

@export var damage: int = 10

var _active: bool = false
var _debug_mesh: MeshInstance3D

func _ready() -> void:
	monitoring = false
	area_entered.connect(_on_area_entered)
	_debug_mesh = get_node_or_null("DebugMesh")
	if _debug_mesh:
		_debug_mesh.add_to_group("hitbox_debug")
		_debug_mesh.visible = false

func activate() -> void:
	_active = true
	monitoring = true
	if _debug_mesh and DebugManager.hitbox_visible:
		_debug_mesh.visible = true

func deactivate() -> void:
	_active = false
	monitoring = false
	if _debug_mesh:
		_debug_mesh.visible = false

func _on_area_entered(area: Area3D) -> void:
	if not _active:
		return

	if area.has_method("take_damage"):
		area.take_damage(damage)
