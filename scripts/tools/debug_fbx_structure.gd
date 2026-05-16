extends Node

func _ready() -> void:
	var fbx = preload("res://assets/player/Idle.fbx")
	var instance = fbx.instantiate()
	add_child(instance)

	print("=== FBX Structure ===")
	_print_tree(instance, 0)

	var anim_player: AnimationPlayer = instance.get_node_or_null("AnimationPlayer")
	if anim_player:
		print("\n=== AnimationPlayer animations ===")
		for anim_name in anim_player.get_animation_list():
			var anim = anim_player.get_animation(anim_name)
			print("Animation: ", anim_name, " (", anim.get_track_count(), " tracks)")
			if anim.get_track_count() > 0:
				print("  First track path: ", anim.track_get_path(0))

	get_tree().quit()

func _print_tree(node: Node, indent: int) -> void:
	var prefix = "  ".repeat(indent)
	print(prefix, node.name, " (", node.get_class(), ")")
	for child in node.get_children():
		_print_tree(child, indent + 1)
