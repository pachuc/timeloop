extends CharacterBody3D

@export var move_speed: float = 5.0
@export var rotation_speed: float = 10.0
@export var knockback_force: float = 8.0
@export var knockback_friction: float = 10.0
@export var stagger_duration: float = 0.6

@onready var animation_tree: AnimationTree = $AnimationTree
@onready var model: Node3D = $Model
@onready var anim_player: AnimationPlayer = $AnimationPlayer
@onready var hitbox: Area3D = $Hitbox
@onready var hurtbox: Area3D = $Hurtbox
@onready var hp_bar: Node3D = $HPBar
@onready var hp_blocks: Array[Sprite3D] = [
	$HPBar/Fill1,
	$HPBar/Fill2,
	$HPBar/Fill3,
	$HPBar/Fill4,
	$HPBar/Fill5
]

var animation_state: AnimationNodeStateMachinePlayback
var _current_facing_angle: float = 0.0
var _target_facing_angle: float = 0.0
var _animations_ready: bool = false
var _is_attacking: bool = false
var _next_punch: int = 0  # 0 = punch, 1 = cross_punch
var _attack_buffered: bool = false
var _attack_connected: bool = false  # True once we've entered a punch state
var _is_staggering: bool = false
var _stagger_timer: float = 0.0
var _knockback_velocity: Vector3 = Vector3.ZERO
var _camera: Camera3D
var _is_dead: bool = false

const ATTACK_ANIM_SPEED: float = 2.0
const BLOOD_EFFECT = preload("res://scenes/blood_effect.tscn")

func _ready() -> void:
	_setup_animations()
	hurtbox.died.connect(_on_died)
	hurtbox.damage_taken.connect(_on_damage_taken)

func _setup_animations() -> void:
	# Disable AnimationTree during setup to prevent interference
	animation_tree.active = false

	# AnimationPlayer and animations are set up in the scene file
	# Just verify they're loaded correctly
	print("Animation library contents: ", anim_player.get_animation_list())

	# Set up the AnimationTree state machine
	var state_machine := AnimationNodeStateMachine.new()

	# Add animation nodes
	var idle_node := AnimationNodeAnimation.new()
	idle_node.animation = "idle"
	state_machine.add_node("idle", idle_node, Vector2(0, 0))

	var running_node := AnimationNodeAnimation.new()
	running_node.animation = "running"
	state_machine.add_node("running", running_node, Vector2(200, 0))

	# Create punch blend tree with time scale
	var punch_blend := AnimationNodeBlendTree.new()
	var punch_anim_node := AnimationNodeAnimation.new()
	punch_anim_node.animation = "punch"
	var punch_timescale := AnimationNodeTimeScale.new()
	punch_blend.add_node("animation", punch_anim_node, Vector2(0, 0))
	punch_blend.add_node("timescale", punch_timescale, Vector2(200, 0))
	punch_blend.connect_node("timescale", 0, "animation")
	punch_blend.connect_node("output", 0, "timescale")
	state_machine.add_node("punch", punch_blend, Vector2(100, 100))

	# Create cross punch blend tree with time scale
	var cross_blend := AnimationNodeBlendTree.new()
	var cross_anim_node := AnimationNodeAnimation.new()
	cross_anim_node.animation = "cross_punch"
	var cross_timescale := AnimationNodeTimeScale.new()
	cross_blend.add_node("animation", cross_anim_node, Vector2(0, 0))
	cross_blend.add_node("timescale", cross_timescale, Vector2(200, 0))
	cross_blend.connect_node("timescale", 0, "animation")
	cross_blend.connect_node("output", 0, "timescale")
	state_machine.add_node("cross_punch", cross_blend, Vector2(200, 100))

	# Add transitions
	var idle_to_running := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("idle", "running", idle_to_running)

	var running_to_idle := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("running", "idle", running_to_idle)

	# Punch transitions - auto-advance back to idle when done
	var idle_to_punch := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("idle", "punch", idle_to_punch)

	var running_to_punch := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("running", "punch", running_to_punch)

	var punch_to_idle := AnimationNodeStateMachineTransition.new()
	punch_to_idle.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	punch_to_idle.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	state_machine.add_transition("punch", "idle", punch_to_idle)

	var punch_to_cross := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("punch", "cross_punch", punch_to_cross)

	# Cross punch transitions
	var idle_to_cross := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("idle", "cross_punch", idle_to_cross)

	var running_to_cross := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("running", "cross_punch", running_to_cross)

	var cross_to_idle := AnimationNodeStateMachineTransition.new()
	cross_to_idle.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	cross_to_idle.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	state_machine.add_transition("cross_punch", "idle", cross_to_idle)

	var cross_to_punch := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("cross_punch", "punch", cross_to_punch)

	# Stagger node
	var stagger_node := AnimationNodeAnimation.new()
	stagger_node.animation = "stagger"
	state_machine.add_node("stagger", stagger_node, Vector2(0, 100))

	# Stagger transitions - can be triggered from any state
	var idle_to_stagger := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("idle", "stagger", idle_to_stagger)

	var running_to_stagger := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("running", "stagger", running_to_stagger)

	var punch_to_stagger := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("punch", "stagger", punch_to_stagger)

	var cross_to_stagger := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("cross_punch", "stagger", cross_to_stagger)

	# Auto-return to idle after stagger
	var stagger_to_idle := AnimationNodeStateMachineTransition.new()
	stagger_to_idle.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	stagger_to_idle.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	state_machine.add_transition("stagger", "idle", stagger_to_idle)

	# Allow manual transition from stagger to running (for when player moves after stagger ends)
	var stagger_to_running := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("stagger", "running", stagger_to_running)

	# Set the state machine as root
	animation_tree.tree_root = state_machine
	animation_tree.active = true

	# Get the playback reference
	animation_state = animation_tree.get("parameters/playback")

	_animations_ready = true

	# Wait a frame for AnimationTree to initialize, then start idle
	await get_tree().process_frame
	animation_state.start("idle")

func _unhandled_input(event: InputEvent) -> void:
	if not _animations_ready:
		return

	if event.is_action_pressed("attack"):
		_handle_attack()

func _physics_process(delta: float) -> void:
	if not _animations_ready or _is_dead:
		return

	# Handle stagger state
	if _is_staggering:
		_handle_staggering(delta)
		move_and_slide()
		return

	# Check if attack animation finished
	_check_attack_finished()

	# Don't allow movement while attacking
	if _is_attacking:
		velocity = Vector3.ZERO
		move_and_slide()
		return

	var input_dir := _get_input_direction()

	if input_dir != Vector2.ZERO:
		_handle_movement(input_dir, delta)
	else:
		_handle_idle()

	move_and_slide()

func _get_input_direction() -> Vector2:
	var input_dir := Vector2.ZERO

	if Input.is_action_pressed("ui_right"):
		input_dir.x += 1
	if Input.is_action_pressed("ui_left"):
		input_dir.x -= 1
	if Input.is_action_pressed("ui_down"):
		input_dir.y += 1
	if Input.is_action_pressed("ui_up"):
		input_dir.y -= 1

	return input_dir.normalized()

func _handle_movement(input_dir: Vector2, delta: float) -> void:
	# Convert to isometric world direction for camera at (5,5,5)
	# Up = away from camera (-X, -Z), Down = towards camera (+X, +Z)
	# Right = (+X, -Z), Left = (-X, +Z)
	var move_dir := Vector3(
		input_dir.x + input_dir.y,
		0,
		-input_dir.x + input_dir.y
	).normalized()

	# Calculate target angle from movement direction
	_target_facing_angle = atan2(move_dir.x, move_dir.z)

	# Smoothly rotate towards movement direction
	_current_facing_angle = lerp_angle(_current_facing_angle, _target_facing_angle, rotation_speed * delta)
	rotation.y = _current_facing_angle

	# Apply movement
	velocity = move_dir * move_speed

	# Play running animation
	if animation_state.get_current_node() != "running":
		animation_state.travel("running")

func _handle_idle() -> void:
	velocity = Vector3.ZERO

	if animation_state.get_current_node() != "idle":
		animation_state.travel("idle")

func _handle_attack() -> void:
	# If already attacking, buffer the input for when current attack finishes
	if _is_attacking:
		_attack_buffered = true
		return

	_start_attack()

func _start_attack() -> void:
	_is_attacking = true
	_attack_buffered = false
	_attack_connected = false

	if _next_punch == 0:
		animation_tree.set("parameters/punch/timescale/scale", ATTACK_ANIM_SPEED)
		animation_state.travel("punch")
		_next_punch = 1
	else:
		animation_tree.set("parameters/cross_punch/timescale/scale", ATTACK_ANIM_SPEED)
		animation_state.travel("cross_punch")
		_next_punch = 0

	# Hitbox activation is handled by method call tracks in the animation files
	# Edit animations/player/punch.tres or cross_punch.tres to adjust timing

func _check_attack_finished() -> void:
	if not _is_attacking:
		return

	var current_node := animation_state.get_current_node()
	var in_punch_state := current_node == "punch" or current_node == "cross_punch"

	# Wait until we've actually entered a punch state
	if in_punch_state:
		_attack_connected = true

	# Only consider attack finished after we've been in a punch state and left it
	if _attack_connected and not in_punch_state:
		_is_attacking = false
		_attack_connected = false
		hitbox.deactivate()

		# If attack was buffered, start the next attack immediately
		if _attack_buffered:
			_start_attack()

func _process(_delta: float) -> void:
	# Billboard the HP bar to always face the camera
	if hp_bar.visible:
		if not _camera:
			_camera = get_viewport().get_camera_3d()
		if _camera:
			hp_bar.global_rotation = _camera.global_rotation

func _on_damage_taken(_amount: int) -> void:
	# Show HP bar
	hp_bar.visible = true

	# Spawn blood effect
	var blood = BLOOD_EFFECT.instantiate()
	get_tree().current_scene.add_child(blood)
	blood.global_position = global_position + Vector3(0, 1.0, 0)  # Spawn at chest height

	# Update HP blocks visibility based on current HP
	# Each block represents 20 HP (5 blocks x 20 HP = 100 HP)
	var hp: int = hurtbox.current_hp
	hp_blocks[0].visible = hp > 0   # Block 1: 1-20 HP
	hp_blocks[1].visible = hp > 20  # Block 2: 21-40 HP
	hp_blocks[2].visible = hp > 40  # Block 3: 41-60 HP
	hp_blocks[3].visible = hp > 60  # Block 4: 61-80 HP
	hp_blocks[4].visible = hp > 80  # Block 5: 81-100 HP

	# Find the attacker (mutant) and apply stagger
	var mutants = get_tree().get_nodes_in_group("mutant")
	var closest_mutant: Node3D = null
	var closest_distance: float = INF

	for mutant in mutants:
		var dist: float = global_position.distance_to(mutant.global_position)
		if dist < closest_distance:
			closest_distance = dist
			closest_mutant = mutant

	if closest_mutant:
		# Calculate direction from mutant to player (knockback direction)
		var knockback_dir: Vector3 = (global_position - closest_mutant.global_position).normalized()
		knockback_dir.y = 0

		# Turn player to face the mutant
		var dir_to_mutant: Vector3 = -knockback_dir
		_current_facing_angle = atan2(dir_to_mutant.x, dir_to_mutant.z)
		rotation.y = _current_facing_angle

		# Apply knockback
		_knockback_velocity = knockback_dir * knockback_force

	# Enter stagger state - reset all attack state
	_is_staggering = true
	_stagger_timer = stagger_duration
	_is_attacking = false
	_attack_buffered = false
	_attack_connected = false
	hitbox.deactivate()
	animation_state.travel("stagger")

func _handle_staggering(delta: float) -> void:
	# Apply knockback with friction
	velocity = _knockback_velocity
	_knockback_velocity = _knockback_velocity.move_toward(Vector3.ZERO, knockback_friction * delta)

	# Count down stagger timer
	_stagger_timer -= delta

	# Check if stagger duration finished
	if _stagger_timer <= 0:
		_is_staggering = false
		_knockback_velocity = Vector3.ZERO
		animation_state.travel("idle")

func _on_died() -> void:
	_is_dead = true
	velocity = Vector3.ZERO
	set_physics_process(false)
	print("Player died!")
