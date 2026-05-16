extends CharacterBody3D

@export var move_speed: float = 3.5
@export var rotation_speed: float = 8.0
@export var knockback_force: float = 12.0
@export var knockback_friction: float = 8.0
@export var stagger_duration: float = 0.8
@export var aggro_range: float = 8.0
@export var attack_range: float = 2.0
@export var attack_damage: int = 20

@onready var animation_tree: AnimationTree = $AnimationTree
@onready var model: Node3D = $Model
@onready var anim_player: AnimationPlayer = $AnimationPlayer
@onready var hurtbox: Area3D = $Hurtbox
@onready var hitbox: Area3D = $Hitbox
@onready var hp_bar: Node3D = $HPBar
@onready var hp_blocks: Array[Sprite3D] = [
	$HPBar/Fill1,
	$HPBar/Fill2,
	$HPBar/Fill3,
	$HPBar/Fill4
]

var animation_state: AnimationNodeStateMachinePlayback
var _is_dead: bool = false
var _camera: Camera3D
var _current_facing_angle: float = 0.0
var _target_facing_angle: float = 0.0
var _animations_ready: bool = false

# AI state
enum AIState { IDLE, CHASING, ATTACKING, STAGGERING }
var _ai_state: AIState = AIState.IDLE
var _knockback_velocity: Vector3 = Vector3.ZERO
var _is_staggering: bool = false
var _stagger_timer: float = 0.0
var _is_attacking: bool = false
var _attack_connected: bool = false

const BLOOD_EFFECT = preload("res://scenes/blood_effect.tscn")
const ATTACK_ANIM_SPEED: float = 2.0

func _ready() -> void:
	_setup_animations()
	hurtbox.died.connect(_on_died)
	hurtbox.damage_taken.connect(_on_damage_taken)

func _setup_animations() -> void:
	# Disable AnimationTree during setup
	animation_tree.active = false

	# AnimationPlayer and animations are set up in the scene file
	print("Mutant: Animation library contents: ", anim_player.get_animation_list())

	# Set up the AnimationTree state machine
	var state_machine := AnimationNodeStateMachine.new()

	var idle_node := AnimationNodeAnimation.new()
	idle_node.animation = "idle"
	state_machine.add_node("idle", idle_node, Vector2(0, 0))

	var running_node := AnimationNodeAnimation.new()
	running_node.animation = "running"
	state_machine.add_node("running", running_node, Vector2(200, 0))

	var stagger_node := AnimationNodeAnimation.new()
	stagger_node.animation = "stagger"
	state_machine.add_node("stagger", stagger_node, Vector2(100, 100))

	# Create attack blend tree with time scale
	var attack_blend := AnimationNodeBlendTree.new()
	var attack_anim_node := AnimationNodeAnimation.new()
	attack_anim_node.animation = "attack"
	var attack_timescale := AnimationNodeTimeScale.new()
	attack_blend.add_node("animation", attack_anim_node, Vector2(0, 0))
	attack_blend.add_node("timescale", attack_timescale, Vector2(200, 0))
	attack_blend.connect_node("timescale", 0, "animation")
	attack_blend.connect_node("output", 0, "timescale")
	state_machine.add_node("attack", attack_blend, Vector2(100, -100))

	var idle_to_running := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("idle", "running", idle_to_running)

	var running_to_idle := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("running", "idle", running_to_idle)

	# Stagger transitions - can be triggered from any state
	var idle_to_stagger := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("idle", "stagger", idle_to_stagger)

	var running_to_stagger := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("running", "stagger", running_to_stagger)

	# Auto-return to idle after stagger
	var stagger_to_idle := AnimationNodeStateMachineTransition.new()
	stagger_to_idle.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	stagger_to_idle.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	state_machine.add_transition("stagger", "idle", stagger_to_idle)

	# Allow manual transition from stagger to running
	var stagger_to_running := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("stagger", "running", stagger_to_running)

	# Attack transitions
	var idle_to_attack := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("idle", "attack", idle_to_attack)

	var running_to_attack := AnimationNodeStateMachineTransition.new()
	state_machine.add_transition("running", "attack", running_to_attack)

	# Auto-return to idle after attack
	var attack_to_idle := AnimationNodeStateMachineTransition.new()
	attack_to_idle.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	attack_to_idle.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	state_machine.add_transition("attack", "idle", attack_to_idle)

	animation_tree.tree_root = state_machine
	animation_tree.active = true

	animation_state = animation_tree.get("parameters/playback")

	_animations_ready = true

	await get_tree().process_frame
	animation_state.start("idle")

func _on_damage_taken(_amount: int) -> void:
	# Show HP bar
	hp_bar.visible = true

	# Spawn blood effect
	var blood = BLOOD_EFFECT.instantiate()
	get_tree().current_scene.add_child(blood)
	blood.global_position = global_position + Vector3(0, 1.2, 0)  # Spawn at chest height

	# Update HP blocks visibility based on current HP
	# Each block represents 25 HP (4 blocks x 25 HP = 100 HP)
	var hp: int = hurtbox.current_hp
	hp_blocks[0].visible = hp > 0   # Block 1: 1-25 HP
	hp_blocks[1].visible = hp > 25  # Block 2: 26-50 HP
	hp_blocks[2].visible = hp > 50  # Block 3: 51-75 HP
	hp_blocks[3].visible = hp > 75  # Block 4: 76-100 HP

	# Find the player and apply stagger
	var player = get_tree().get_first_node_in_group("player")
	if player:
		# Calculate direction from player to mutant (knockback direction)
		var knockback_dir: Vector3 = (global_position - player.global_position).normalized()
		knockback_dir.y = 0

		# Turn mutant to face the player
		var dir_to_player: Vector3 = -knockback_dir
		_current_facing_angle = atan2(dir_to_player.x, dir_to_player.z)
		rotation.y = _current_facing_angle

		# Apply knockback
		_knockback_velocity = knockback_dir * knockback_force

	# Enter stagger state - reset all attack state
	_ai_state = AIState.STAGGERING
	_is_staggering = true
	_stagger_timer = stagger_duration
	_is_attacking = false
	_attack_connected = false
	hitbox.deactivate()
	animation_state.travel("stagger")

func _on_died() -> void:
	_is_dead = true
	velocity = Vector3.ZERO
	# Disable collision and hide or queue_free
	set_physics_process(false)
	queue_free()

func _process(_delta: float) -> void:
	# Billboard the HP bar to always face the camera
	if hp_bar.visible:
		if not _camera:
			_camera = get_viewport().get_camera_3d()
		if _camera:
			hp_bar.global_rotation = _camera.global_rotation

func _physics_process(delta: float) -> void:
	if not _animations_ready or _is_dead:
		return

	match _ai_state:
		AIState.IDLE:
			_handle_idle()
		AIState.CHASING:
			_handle_chasing(delta)
		AIState.STAGGERING:
			_handle_staggering(delta)
		AIState.ATTACKING:
			_handle_attacking(delta)

	move_and_slide()

func _handle_idle() -> void:
	velocity = Vector3.ZERO

	# Check if player enters aggro range
	var player = get_tree().get_first_node_in_group("player")
	if player:
		var distance_to_player := global_position.distance_to(player.global_position)
		if distance_to_player <= aggro_range:
			# Player entered aggro range, start chasing
			_ai_state = AIState.CHASING
			if animation_state.get_current_node() != "running":
				animation_state.travel("running")

func _handle_chasing(delta: float) -> void:
	# Check if player is in attack range
	if _try_attack():
		return

	var player = get_tree().get_first_node_in_group("player")
	if not player:
		velocity = Vector3.ZERO
		return

	# Calculate direction to player
	var direction: Vector3 = (player.global_position - global_position).normalized()
	direction.y = 0

	# Calculate target angle from movement direction
	_target_facing_angle = atan2(direction.x, direction.z)

	# Smoothly rotate towards player
	_current_facing_angle = lerp_angle(_current_facing_angle, _target_facing_angle, rotation_speed * delta)
	rotation.y = _current_facing_angle

	# Apply movement
	velocity = direction * move_speed

	# Play running animation
	if animation_state.get_current_node() != "running":
		animation_state.travel("running")

func _handle_staggering(delta: float) -> void:
	# Apply knockback with friction
	velocity = _knockback_velocity
	_knockback_velocity = _knockback_velocity.move_toward(Vector3.ZERO, knockback_friction * delta)

	# Count down stagger timer
	_stagger_timer -= delta

	# Check if stagger duration finished
	if _stagger_timer <= 0:
		# Stagger finished, return to chasing
		_is_staggering = false
		_knockback_velocity = Vector3.ZERO
		_ai_state = AIState.CHASING
		animation_state.travel("running")

func _try_attack() -> bool:
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		return false

	var distance_to_player := global_position.distance_to(player.global_position)
	if distance_to_player <= attack_range:
		# Face the player
		var dir_to_player: Vector3 = (player.global_position - global_position).normalized()
		dir_to_player.y = 0
		_current_facing_angle = atan2(dir_to_player.x, dir_to_player.z)
		rotation.y = _current_facing_angle

		# Start attack
		_ai_state = AIState.ATTACKING
		_is_attacking = true
		_attack_connected = false
		velocity = Vector3.ZERO
		animation_tree.set("parameters/attack/timescale/scale", ATTACK_ANIM_SPEED)
		animation_state.travel("attack")
		# Hitbox activation is handled by method call tracks in the animation
		return true

	return false

func _handle_attacking(_delta: float) -> void:
	velocity = Vector3.ZERO

	# Check if attack animation finished
	var current_node := animation_state.get_current_node()
	var in_attack_state := current_node == "attack"

	# Wait until we've actually entered the attack state
	if in_attack_state:
		_attack_connected = true

	# Only consider attack finished after we've been in attack state and left it
	if _attack_connected and not in_attack_state:
		_is_attacking = false
		_attack_connected = false
		hitbox.deactivate()
		# Return to chasing the player
		_ai_state = AIState.CHASING
		animation_state.travel("running")
