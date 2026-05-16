extends GPUParticles3D

func _ready() -> void:
	emitting = true
	# Delete after particles finish (lifetime + small buffer)
	await get_tree().create_timer(lifetime + 0.1).timeout
	queue_free()
