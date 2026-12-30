extends MPFSlide

enum State { INSTRUCTIONS, PLAYING, MISS_VIDEO, END_VIDEO }
var paused_music_players: Array[AudioStreamPlayer] = []
var paused_music_positions: Array[float] = []
var saved_music_streams: Array[AudioStream] = []

# Ordered left-to-right across the screen for intuitive flipper movement:
# Lane 0 = Weasel 3 (Green), Lane 1 = Weasel 1 (White), Lane 2 = Weasel 4 (Blue), Lane 3 = Weasel 2 (Pink)
@export var lane_smash_positions: Array[Vector2] = [
    Vector2(656.0, 270.0),  # Lane 0: Weasel 3 (Green coat)
    Vector2(886.0, 486.0),  # Lane 1: Weasel 1 (White coat)
    Vector2(1300.0, 151.0), # Lane 2: Weasel 4 (Blue shirt)
    Vector2(1318.0, 335.0)  # Lane 3: Weasel 2 (Pink coat)
]
@export var lane_rest_y: Array[float] = [
    450.0, # Lane 0: Weasel 3 (Green coat)
    560.0, # Lane 1: Weasel 1 (White coat)
    240.0, # Lane 2: Weasel 4 (Blue shirt)
    480.0  # Lane 3: Weasel 2 (Pink coat)
]
@export var game_duration: float = 20.0
@export var target_hits: int = 8
@export var max_misses: int = 3
@export var weasel_up_hold_time: float = 1.0
@export var completion_bonus: int = 2000000

# Maps each weasel video index (0=Weasel1, 1=Weasel2, 2=Weasel3, 3=Weasel4) to its left-to-right lane index
const WEASEL_TO_LANE: Array[int] = [1, 3, 0, 2]

@onready var player_a: VideoStreamPlayer = $MPFVideoPlayer
@onready var player_b: VideoStreamPlayer = $MPFVideoPlayer2
@onready var mallet: Node2D = $Mallet
@onready var hit_label: Label = $HitCounterLabel
@onready var timer_label: Label = $TimerLabel
@onready var miss_label: Label = $MissLabel
@onready var bonus_label: Label = $BonusLabel
@onready var control_overlay: Control = $ControlOverlay

var vid_instructions: VideoStream = preload("res://videos/instructions.ogv")
var vid_miss: VideoStream = preload("res://videos/miss.ogv")
var vid_pass: VideoStream = preload("res://videos/pass.ogv")
var vid_fail: VideoStream = preload("res://videos/fail.ogv")

# Index 0 = White coat (1), 1 = Pink coat (2), 2 = Green coat (3), 3 = Blue shirt (4)
var up_videos: Array[VideoStream] = [
    preload("res://videos/weasel1up.ogv"),
    preload("res://videos/weasel2up.ogv"),
    preload("res://videos/weasel3up.ogv"),
    preload("res://videos/weasel4up.ogv")
]

var down_videos: Array[VideoStream] = [
    preload("res://videos/weasel1down.ogv"),
    preload("res://videos/weasel2down.ogv"),
    preload("res://videos/weasel3down.ogv"),
    preload("res://videos/weasel4down.ogv")
]

var active_player: VideoStreamPlayer
var pending_player: VideoStreamPlayer

var state: State = State.INSTRUCTIONS
var current_lane: int = 1
var active_weasel_idx: int = -1
var weasel_going_up: bool = false
var weasel_vulnerable: bool = false
var weasel_hit_this_cycle: bool = false
var is_smashing: bool = false

var hits_scored: int = 0
var misses_count: int = 0
var time_remaining: float = 20.0
var cycle_id: int = 0

func _get_rest_y() -> float:
    return lane_rest_y[current_lane]

func _ready() -> void:
    _set_base_music_paused(true)
    MPF.server.add_event_handler("weasel_move_left", _on_move_left)
    MPF.server.add_event_handler("weasel_move_right", _on_move_right)
    MPF.server.add_event_handler("weasel_smash", _on_smash)
    MPF.server.add_event_handler("weasel_skip_instructions", _on_skip_instructions)

    active_player = player_a
    player_a.finished.connect(func(): _on_player_finished(player_a))
    player_b.finished.connect(func(): _on_player_finished(player_b))
    mallet.position = Vector2(lane_smash_positions[current_lane].x, _get_rest_y())
    _set_gameplay_ui_visible(false)
    bonus_label.visible = false
    control_overlay.visible = true
    _play_video(vid_instructions)

func _exit_tree() -> void:
    _set_base_music_paused(false)
    MPF.server.remove_event_handler("weasel_move_left", _on_move_left)
    MPF.server.remove_event_handler("weasel_move_right", _on_move_right)
    MPF.server.remove_event_handler("weasel_smash", _on_smash)
    MPF.server.remove_event_handler("weasel_skip_instructions", _on_skip_instructions)

func _process(delta: float) -> void:
    # Swap double-buffered video players only after the incoming stream has decoded its first frame
    if pending_player != null and pending_player.stream_position > 0.0:
        var old_player := active_player
        active_player = pending_player
        pending_player = null
        active_player.move_to_front()
        _bring_overlays_to_front()
        old_player.stop()

    if state != State.PLAYING:
        return

    time_remaining -= delta
    if time_remaining <= 0.0:
        time_remaining = 0.0
        _update_hud()
        _trigger_end(false)
        return

    _update_hud()

func _bring_overlays_to_front() -> void:
    control_overlay.move_to_front()
    bonus_label.move_to_front()
    mallet.move_to_front()
    hit_label.move_to_front()
    timer_label.move_to_front()
    miss_label.move_to_front()

func _play_video(stream: VideoStream) -> void:
    var next_player := player_b if active_player == player_a else player_a
    next_player.stream = stream
    next_player.play()
    pending_player = next_player

func _on_player_finished(who: VideoStreamPlayer) -> void:
    if who == active_player and pending_player == null:
        _on_video_finished()

func _set_gameplay_ui_visible(visible_flag: bool) -> void:
    mallet.visible = visible_flag
    hit_label.visible = visible_flag
    timer_label.visible = visible_flag
    miss_label.visible = visible_flag

func _start_gameplay() -> void:
    state = State.PLAYING
    hits_scored = 0
    misses_count = 0
    time_remaining = game_duration
    _set_gameplay_ui_visible(true)
    control_overlay.visible = true
    _update_hud()
    _spawn_next_weasel()

func _spawn_next_weasel() -> void:
    if state != State.PLAYING:
        return

    cycle_id += 1
    weasel_hit_this_cycle = false

    # Pick a random weasel (0-3) without repeating the exact same one twice in a row
    var next_weasel := randi() % 4
    if next_weasel == active_weasel_idx:
        next_weasel = (next_weasel + 1) % 4
    active_weasel_idx = next_weasel

    weasel_going_up = true
    weasel_vulnerable = true
    _play_video(up_videos[active_weasel_idx])

func _hold_weasel_up(this_cycle: int) -> void:
    # Hold the final up frame for 1.0 second before playing the down video
    await get_tree().create_timer(weasel_up_hold_time).timeout
    if state != State.PLAYING or cycle_id != this_cycle or weasel_hit_this_cycle:
        return

    weasel_vulnerable = false
    _play_video(down_videos[active_weasel_idx])

func _on_video_finished() -> void:
    match state:
        State.INSTRUCTIONS:
            _start_gameplay()
        State.PLAYING:
            if weasel_going_up:
                weasel_going_up = false
                if not weasel_hit_this_cycle:
                    _hold_weasel_up(cycle_id)
            elif not weasel_vulnerable:
                _spawn_next_weasel()
        State.MISS_VIDEO:
            if misses_count >= max_misses:
                _trigger_end(false)
            else:
                state = State.PLAYING
                _set_gameplay_ui_visible(true)
                control_overlay.visible = true
                _spawn_next_weasel()
        State.END_VIDEO:
            await _set_base_music_paused(false)
            MPF.server.send_event("weasel_mode_finished")

func _on_skip_instructions(_args: Dictionary) -> void:
    if state != State.INSTRUCTIONS:
        return
    _start_gameplay()

func _on_move_left(_args: Dictionary) -> void:
    if state != State.PLAYING or is_smashing:
        return
    current_lane = max(0, current_lane - 1)
    _move_mallet()

func _on_move_right(_args: Dictionary) -> void:
    if state != State.PLAYING or is_smashing:
        return
    current_lane = min(lane_smash_positions.size() - 1, current_lane + 1)
    _move_mallet()

func _move_mallet() -> void:
    var tween := create_tween()
    tween.tween_property(mallet, "position", Vector2(lane_smash_positions[current_lane].x, _get_rest_y()), 0.07)

func _on_smash(_args: Dictionary) -> void:
    if state != State.PLAYING or is_smashing:
        return
    is_smashing = true
    MPF.server.send_event("weasel_mallet_swing")

    var target_pos: Vector2 = lane_smash_positions[current_lane]
    var rest_y := _get_rest_y()
    var rest_pos := Vector2(target_pos.x, rest_y)
    var windup_pos := Vector2(target_pos.x, rest_y + 45.0)

    var tween := create_tween()
    tween.tween_property(mallet, "position", windup_pos, 0.05)
    tween.parallel().tween_property(mallet, "rotation_degrees", -35.0, 0.05)

    tween.tween_property(mallet, "position", target_pos, 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
    tween.parallel().tween_property(mallet, "rotation_degrees", 32.0, 0.08)
    tween.parallel().tween_property(mallet, "scale", Vector2(1.22, 0.85), 0.08)

    tween.tween_callback(_evaluate_smash)
    tween.tween_property(mallet, "modulate", Color(1.6, 1.5, 0.7, 1.0), 0.04)
    tween.tween_interval(0.06)

    tween.tween_property(mallet, "position", rest_pos, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
    tween.parallel().tween_property(mallet, "rotation_degrees", 0.0, 0.14)
    tween.parallel().tween_property(mallet, "scale", Vector2.ONE, 0.14)
    tween.parallel().tween_property(mallet, "modulate", Color.WHITE, 0.14)
    tween.tween_callback(func(): is_smashing = false)

func _evaluate_smash() -> void:
    if state != State.PLAYING:
        return

    var target_lane := WEASEL_TO_LANE[active_weasel_idx]
    if weasel_vulnerable and not weasel_hit_this_cycle and current_lane == target_lane:
        weasel_hit_this_cycle = true
        weasel_going_up = false
        weasel_vulnerable = false
        cycle_id += 1
        hits_scored += 1
        MPF.server.send_event("weasel_hit_standard")
        _spawn_hit_impact(lane_smash_positions[current_lane])
        _update_hud()

        if hits_scored >= target_hits:
            _trigger_end(true)
        else:
            _play_video(down_videos[active_weasel_idx])
    else:
        cycle_id += 1
        weasel_going_up = false
        weasel_vulnerable = false
        misses_count += 1
        _update_hud()
        state = State.MISS_VIDEO
        _set_gameplay_ui_visible(false)
        control_overlay.visible = false
        _play_video(vid_miss)

func _spawn_hit_impact(hit_pos: Vector2) -> void:
    _shake_screen()

    # 1. Create a comic-book starburst polygon at the weasel's head
    var burst := Polygon2D.new()
    var points := PackedVector2Array()
    var num_spikes := 12
    for i in range(num_spikes * 2):
        var angle := (PI * i) / num_spikes
        var radius := 145.0 if i % 2 == 0 else 72.0
        points.append(Vector2(cos(angle), sin(angle)) * radius)
    burst.polygon = points
    burst.color = Color(1.0, 0.9, 0.15, 0.95)
    burst.position = hit_pos
    burst.scale = Vector2(0.2, 0.2)
    add_child(burst)

    # 2. Create floating "WHACK! +250,000" text on top of the starburst
    var popup := Label.new()
    popup.text = "WHACK!\n+250,000"
    popup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    popup.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    popup.size = Vector2(460, 160)
    popup.position = hit_pos - Vector2(230, 80)
    popup.pivot_offset = Vector2(230, 80)
    popup.add_theme_font_override("font", hit_label.get_theme_font("font"))
    popup.add_theme_font_size_override("font_size", 56)
    popup.add_theme_color_override("font_color", Color(1.0, 0.2, 0.15))
    popup.add_theme_color_override("font_outline_color", Color.BLACK)
    popup.add_theme_constant_override("outline_size", 14)
    popup.scale = Vector2(0.4, 0.4)
    add_child(popup)

    # 3. Animate starburst expansion + popup float & fade, then clean up nodes
    var tween := create_tween()
    tween.tween_property(burst, "scale", Vector2(1.25, 1.25), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
    tween.parallel().tween_property(burst, "rotation_degrees", 25.0, 0.35)
    tween.parallel().tween_property(popup, "scale", Vector2(1.15, 1.15), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
    tween.parallel().tween_property(popup, "position:y", popup.position.y - 75.0, 0.45).set_ease(Tween.EASE_OUT)
    tween.tween_property(burst, "modulate:a", 0.0, 0.22)
    tween.parallel().tween_property(popup, "modulate:a", 0.0, 0.22)
    tween.tween_callback(burst.queue_free)
    tween.tween_callback(popup.queue_free)

func _shake_screen() -> void:
    var shake := create_tween()
    shake.tween_property(active_player, "modulate", Color(1.45, 1.45, 1.35, 1.0), 0.03)
    shake.parallel().tween_property(active_player, "position", Vector2(-14, 10), 0.03)
    shake.tween_property(active_player, "position", Vector2(14, -10), 0.03)
    shake.tween_property(active_player, "position", Vector2(-8, -6), 0.03)
    shake.tween_property(active_player, "position", Vector2.ZERO, 0.03)
    shake.parallel().tween_property(active_player, "modulate", Color.WHITE, 0.06)
func _trigger_end(did_pass: bool) -> void:
    cycle_id += 1
    weasel_going_up = false
    weasel_vulnerable = false
    state = State.END_VIDEO
    _set_gameplay_ui_visible(false)
    control_overlay.visible = false
    if did_pass:
        MPF.server.send_event("weasel_mode_passed")
        bonus_label.text = "COMPLETION BONUS!\n+%s" % _format_number(completion_bonus)
        bonus_label.visible = true
        _play_video(vid_pass)
    else:
        bonus_label.visible = false
        _play_video(vid_fail)

func _format_number(value: int) -> String:
    var s := str(value)
    var res := ""
    for i in range(s.length()):
        if i > 0 and (s.length() - i) % 3 == 0:
            res += ","
        res += s[i]
    return res

func _update_hud() -> void:
    hit_label.text = "WEASELS: %d / %d" % [hits_scored, target_hits]
    timer_label.text = "TIME: %d" % ceil(time_remaining)
    timer_label.modulate = Color(1.0, 0.25, 0.25) if time_remaining <= 5.0 else Color.WHITE
    miss_label.text = "MISSES: %d / %d" % [misses_count, max_misses]

func _set_base_music_paused(paused: bool) -> void:
    if paused:
        paused_music_players.clear()
        paused_music_positions.clear()
        saved_music_streams.clear()
        for node in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
            if node.name == "BaseMusicResumePlayer":
                node.queue_free()
                continue
            var player := node as AudioStreamPlayer
            if player != null and (player.stream is AudioStreamRandomizer or player.stream is AudioStreamOggVorbis) and player.playing:
                var pos: float = player.get_playback_position()
                paused_music_positions.append(pos)
                saved_music_streams.append(player.stream)
                player.stop()
                paused_music_players.append(player)
    else:
        for i in range(saved_music_streams.size()):
            var pos: float = paused_music_positions[i]
            var rand_stream := saved_music_streams[i] as AudioStreamRandomizer
            var resume_player := AudioStreamPlayer.new()
            resume_player.name = "BaseMusicResumePlayer"
            resume_player.bus = "music"
            if rand_stream != null and rand_stream.streams_count > 0:
                resume_player.stream = rand_stream.get_stream(0)
            else:
                resume_player.stream = saved_music_streams[i]
            get_tree().root.add_child(resume_player)
            var cleanup_fn: Callable
            cleanup_fn = func(_args: Dictionary) -> void:
                MPF.server.remove_event_handler("ball_ending", cleanup_fn)
                if is_instance_valid(resume_player):
                    resume_player.queue_free()
            MPF.server.add_event_handler("ball_ending", cleanup_fn)
            resume_player.play(pos)
        paused_music_players.clear()
        paused_music_positions.clear()
        saved_music_streams.clear()