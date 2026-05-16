@tool
extends EditorScript

# Run this script in the editor (Script > Run) to export FBX animations to local .tres files
# This allows you to edit animations in the Godot editor and add method call tracks

const PLAYER_ANIMS = {
	"idle": "res://assets/player/Idle.fbx",
	"running": "res://assets/player/Running.fbx",
	"punch": "res://assets/player/Punching.fbx",
	"cross_punch": "res://assets/player/Cross Punch.fbx",
	"stagger": "res://assets/player/stagger.fbx",
}

const OUTPUT_DIR = "res://animations/player/"

func _run() -> void:
	print("=== Exporting Player Animations ===")

	# Ensure output directory exists
	DirAccess.make_dir_recursive_absolute(OUTPUT_DIR.replace("res://", ProjectSettings.globalize_path("res://")))

	for anim_name in PLAYER_ANIMS:
		var fbx_path: String = PLAYER_ANIMS[anim_name]
		_export_animation(fbx_path, anim_name)

	print("=== Export Complete ===")
	print("Animations saved to: ", OUTPUT_DIR)
	print("You can now edit these animations in the AnimationPlayer and add method call tracks for hitbox activation.")

func _export_animation(fbx_path: String, output_name: String) -> void:
	# Load the FBX scene
	var fbx_scene: PackedScene = load(fbx_path)
	if not fbx_scene:
		push_error("Failed to load: " + fbx_path)
		return

	# Instantiate to access AnimationPlayer
	var instance = fbx_scene.instantiate()
	var anim_player: AnimationPlayer = instance.get_node_or_null("AnimationPlayer")

	if not anim_player:
		push_error("No AnimationPlayer found in: " + fbx_path)
		instance.queue_free()
		return

	# Find the animation (skip RESET)
	var source_anim: Animation = null
	for anim in anim_player.get_animation_list():
		if anim != "RESET":
			source_anim = anim_player.get_animation(anim)
			break

	if not source_anim:
		push_error("No animation found in: " + fbx_path)
		instance.queue_free()
		return

	# Duplicate the animation so we can modify it
	var new_anim: Animation = source_anim.duplicate(true)

	# Remove root motion for locomotion animations
	if output_name in ["running"]:
		_remove_root_motion(new_anim)

	# Set appropriate loop mode
	if output_name in ["idle", "running"]:
		new_anim.loop_mode = Animation.LOOP_LINEAR
	else:
		new_anim.loop_mode = Animation.LOOP_NONE

	# Save the animation
	var output_path = OUTPUT_DIR + output_name + ".tres"
	var err = ResourceSaver.save(new_anim, output_path)

	if err == OK:
		print("Exported: ", output_name, " -> ", output_path, " (", new_anim.length, "s)")
	else:
		push_error("Failed to save: " + output_path + " (error: " + str(err) + ")")

	instance.queue_free()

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
