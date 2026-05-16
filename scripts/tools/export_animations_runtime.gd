extends Node

# Runtime script to export FBX animations to local .tres files
# Can be run as a scene or from command line

const PLAYER_ANIMS = {
	"idle": "res://assets/player/Idle.fbx",
	"running": "res://assets/player/Running.fbx",
	"punch": "res://assets/player/Punching.fbx",
	"cross_punch": "res://assets/player/Cross Punch.fbx",
	"stagger": "res://assets/player/stagger.fbx",
}

const OUTPUT_DIR = "res://animations/player/"

# Hitbox timing configuration (in seconds, at 1x speed)
# Adjust these values or edit the exported .tres files in the Godot editor
const HITBOX_CONFIG = {
	"punch": {"activate": 0.3, "deactivate": 0.5},
	"cross_punch": {"activate": 0.35, "deactivate": 0.55},
}

func _ready() -> void:
	print("=== Exporting Player Animations ===")

	# Ensure output directory exists
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))

	for anim_name in PLAYER_ANIMS:
		var fbx_path: String = PLAYER_ANIMS[anim_name]
		_export_animation(fbx_path, anim_name)

	print("=== Export Complete ===")
	print("Animations saved to: ", OUTPUT_DIR)
	print("")
	print("To adjust hitbox timing:")
	print("  1. Open your Player scene in Godot")
	print("  2. Select Model > AnimationPlayer")
	print("  3. Open the punch or cross_punch animation")
	print("  4. Find the 'Hitbox' method call track at the bottom")
	print("  5. Drag the keyframes to adjust when hitbox activates/deactivates")

	# Exit after export
	get_tree().quit()

func _export_animation(fbx_path: String, output_name: String) -> void:
	var fbx_scene: PackedScene = load(fbx_path)
	if not fbx_scene:
		push_error("Failed to load: " + fbx_path)
		return

	var instance = fbx_scene.instantiate()
	var anim_player: AnimationPlayer = instance.get_node_or_null("AnimationPlayer")

	if not anim_player:
		push_error("No AnimationPlayer found in: " + fbx_path)
		instance.queue_free()
		return

	# Prefer "mixamo_com" as that's the actual Mixamo animation
	# Fall back to first non-RESET animation
	var source_anim: Animation = null
	var source_anim_name: String = ""
	for anim in anim_player.get_animation_list():
		if anim == "mixamo_com":
			source_anim = anim_player.get_animation(anim)
			source_anim_name = anim
			break
		elif anim != "RESET" and source_anim == null:
			source_anim = anim_player.get_animation(anim)
			source_anim_name = anim
	print("  Source animation: ", source_anim_name)

	if not source_anim:
		push_error("No animation found in: " + fbx_path)
		instance.queue_free()
		return

	var new_anim: Animation = source_anim.duplicate(true)

	if output_name in ["running"]:
		_remove_root_motion(new_anim)

	# Remap track paths so AnimationPlayer can be at Player level
	_remap_track_paths(new_anim)

	if output_name in ["idle", "running"]:
		new_anim.loop_mode = Animation.LOOP_LINEAR
	else:
		new_anim.loop_mode = Animation.LOOP_NONE

	# Add hitbox method call tracks for attack animations
	if output_name in HITBOX_CONFIG:
		_add_hitbox_tracks(new_anim, output_name)

	var output_path = OUTPUT_DIR + output_name + ".tres"
	var err = ResourceSaver.save(new_anim, output_path)

	if err == OK:
		print("Exported: ", output_name, " -> ", output_path, " (", snapped(new_anim.length, 0.001), "s)")
	else:
		push_error("Failed to save: " + output_path + " (error: " + str(err) + ")")

	instance.queue_free()

func _add_hitbox_tracks(anim: Animation, anim_name: String) -> void:
	var config = HITBOX_CONFIG[anim_name]

	# AnimationPlayer is now at Player level, Hitbox is also at Player level
	# So the path is just "Hitbox"
	var hitbox_path := NodePath("Hitbox")

	# Add method call track for hitbox
	var track_idx := anim.add_track(Animation.TYPE_METHOD)
	anim.track_set_path(track_idx, hitbox_path)

	# Add activate() call
	anim.track_insert_key(track_idx, config["activate"], {
		"method": "activate",
		"args": []
	})

	# Add deactivate() call
	anim.track_insert_key(track_idx, config["deactivate"], {
		"method": "deactivate",
		"args": []
	})

	print("  Added hitbox track: activate at ", config["activate"], "s, deactivate at ", config["deactivate"], "s")

func _remove_root_motion(anim: Animation) -> void:
	for i in range(anim.get_track_count()):
		var path := anim.track_get_path(i)
		var path_str := str(path)

		if "Hips" in path_str and anim.track_get_type(i) == Animation.TYPE_POSITION_3D:
			var key_count := anim.track_get_key_count(i)
			for k in range(key_count):
				var pos: Vector3 = anim.track_get_key_value(i, k)
				anim.track_set_key_value(i, k, Vector3(0, pos.y, 0))
			print("  Removed root motion from: ", path_str)

func _remap_track_paths(anim: Animation) -> void:
	# Remap track paths from "Skeleton3D:bone" to "Model/Skeleton3D:bone"
	# This allows the AnimationPlayer to be at Player level instead of inside Model
	for i in range(anim.get_track_count()):
		var old_path := anim.track_get_path(i)
		var old_path_str := str(old_path)

		# Replace "Skeleton3D:" with "Model/Skeleton3D:"
		if old_path_str.begins_with("Skeleton3D:"):
			var new_path_str := "Model/" + old_path_str
			anim.track_set_path(i, NodePath(new_path_str))

	print("  Remapped track paths to Model/Skeleton3D")
