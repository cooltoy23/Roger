extends MPFSlide

func _on_video_finished() -> void:
	MPF.server.send_event("attract_video_finished")