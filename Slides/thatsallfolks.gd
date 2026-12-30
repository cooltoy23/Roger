extends MPFSlide

func _on_mpf_video_player_finished() -> void:
    MPF.server.send_event("start_bonus_after_video")
