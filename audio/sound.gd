extends Node

signal requested(sound_request: SoundRequest)


func request(sound_request: SoundRequest) -> void:
	requested.emit(sound_request)
