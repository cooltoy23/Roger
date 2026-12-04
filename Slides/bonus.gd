extends MPFSlide

@export var row_duration: float = 0.825
@export var tick_sound: AudioStream = preload("res://sounds/effects/clicktick.wav")
@export var tick_interval: float = 0.055
@export var tick_volume_db: float = 12.0
@export var ding_sound: AudioStream = preload("res://sounds/effects/bellding.wav")
@export var ding_volume_db: float = 10.0

var _rows: Array = []
var _total_node: Label = null
var _elapsed: float = 0.0
var _rolling: bool = false
var _tick_timer: float = 0.0
var _tick_players: Array[AudioStreamPlayer] = []
var _tick_pool_idx: int = 0
var _ding_player: AudioStreamPlayer = null

func _ready() -> void:
  for i in range(4):
    var player := AudioStreamPlayer.new()
    player.bus = "effects"
    player.stream = tick_sound
    player.volume_db = tick_volume_db
    add_child(player)
    _tick_players.append(player)

  _ding_player = AudioStreamPlayer.new()
  _ding_player.bus = "effects"
  _ding_player.stream = ding_sound
  _ding_player.volume_db = ding_volume_db
  add_child(_ding_player)

  await get_tree().process_frame
  _start_roll()

func _start_roll() -> void:
  var row_nodes := [
    $SwitchesScore,
    $RampsScore,
    $HurryupsScore,
    $SpinnerScore
  ]
  _rows.clear()
  for node in row_nodes:
    if node:
      var target_val: int = node.text.replace(",", "").strip_edges().to_int()
      _rows.append({"node": node, "target": target_val, "last": 0})
      node.text = "0"

  _total_node = $TotalScore
  if _total_node:
    _total_node.text = "0"

  _elapsed = 0.0
  _tick_timer = tick_interval
  _rolling = true

func _process(delta: float) -> void:
  if not _rolling:
    return

  _elapsed += delta
  _tick_timer += delta
  var running_total: int = 0
  var all_done: bool = true
  var active_row: int = -1

  for i in range(_rows.size()):
    var start_time: float = i * row_duration
    var end_time: float = start_time + row_duration
    var local_t: float = clamp((_elapsed - start_time) / row_duration, 0.0, 1.0)
    var eased: float = 1.0 - pow(1.0 - local_t, 2.0)
    var current_val: int = int(round(_rows[i]["target"] * eased))

    if _elapsed >= start_time and _elapsed <= end_time and current_val != _rows[i]["last"]:
      active_row = i
      _rows[i]["last"] = current_val

    _rows[i]["node"].text = _format_commas(current_val)
    running_total += current_val
    if local_t < 1.0:
      all_done = false

  if active_row != -1 and _tick_timer >= tick_interval:
    _play_tick(active_row)
    _tick_timer = 0.0

  if _total_node:
    _total_node.text = _format_commas(running_total)

  if all_done:
    _rolling = false
    if _ding_player and _ding_player.stream:
      _ding_player.play()

func _play_tick(row_index: int) -> void:
  if _tick_players.is_empty() or not tick_sound:
    return
  var player: AudioStreamPlayer = _tick_players[_tick_pool_idx]
  _tick_pool_idx = (_tick_pool_idx + 1) % _tick_players.size()
  player.volume_db = tick_volume_db
  player.pitch_scale = (1.0 + (row_index * 0.06)) * randf_range(0.98, 1.02)
  player.play()

func _format_commas(value: int) -> String:
  var s: String = str(value)
  var out: String = ""
  var count: int = 0
  for i in range(s.length() - 1, -1, -1):
    if count > 0 and count % 3 == 0:
      out = "," + out
    out = s[i] + out
    count += 1
  return out
