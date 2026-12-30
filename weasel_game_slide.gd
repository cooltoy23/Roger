extends MPFSlide

@export var lane_x_positions: Array[float] = [320.0, 520.0, 760.0, 980.0]
@export var mallet_rest_y: float = 620.0
@export var mallet_smash_y: float = 440.0
@export var required_hits_to_win: int = 6

@onready var video_player: MPFVideoPlayer = $VideoPlayer
@onready var mallet: Node2D = $MalletSprite
@onready var smash_sound: AudioStreamPlayer = $SmashSound

var current_lane: int = 1
var hits_scored: int = 0
var is_smashing: bool = false
var mode_ended: bool = false

# Each entry: [start_sec, end_sec, lane_index, is_secret_symbol, already_hit]
var targets: Array = [
	[33.5, 35.8, 1, false, false],
	[38.5, 41.2, 1, false, false],
	[43.5, 46.2, 2, false, false],
	[49.5, 51.8, 0, false, false],
	[53.8, 56.5, 3, false, false],
	[60.5, 63.2, 2, false, false],
	[65.5, 66.8, 0, true,  false], # Secret moon symbol
	[67.5, 69.8, 1, false, false],
	[74.5, 77.2, 3, false, false]
]

func _ready() -> void:
	_update_mallet_position()

func _process(_delta: float) -> void:
	if mode_ended:
		return
	
	# Check win/loss at 1:18 (78.0s) right after the 8th weasel
	if video_player.stream_position >= 78.0:
		mode_ended = true
		if hits_scored >= required_hits_to_win:
			MPF.server.send_event("weasel_mode_won")
		else:
			MPF.server.send_event("weasel_mode_lost")

func _on_move_left(_args: Dictionary) -> void:
	if is_smashing or mode_ended:
		return
	current_lane = max(0, current_lane - 1)
	_update_mallet_position()

func _on_move_right(_args: Dictionary) -> void:
	if is_smashing or mode_ended:
		return
	current_lane = min(lane_x_positions.size() - 1, current_lane + 1)
	_update_mallet_position()

func _update_mallet_position() -> void:
	var tween := create_tween()
	tween.tween_property(mallet, "position:x", lane_x_positions[current_lane], 0.08)

func _on_smash(_args: Dictionary) -> void:
	if is_smashing or mode_ended:
		return
	is_smashing = true
	if smash_sound:
		smash_sound.play()
	
	# Animate mallet swing down and back up
	var tween := create_tween()
	tween.tween_property(mallet, "position:y", mallet_smash_y, 0.07)
	tween.tween_callback(_check_hit)
	tween.tween_property(mallet, "position:y", mallet_rest_y, 0.12)
	tween.tween_callback(func(): is_smashing = false)

func _check_hit() -> void:
	var t: float = video_player.stream_position
	for target in targets:
		if not target[4] and t >= target[0] and t <= target[1] and target[2] == current_lane:
			target[4] = true
			if target[3]:
				MPF.server.send_event("weasel_hit_secret")
			else:
				hits_scored += 1
				MPF.server.send_event("weasel_hit_standard")
			break
