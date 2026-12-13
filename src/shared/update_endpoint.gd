extends Node

const Manifest = preload("res://src/shared/update_manifest.gd")
const CHUNK := 1024
const NETWORK_CHANNELS := 4

@rpc("any_peer", "call_remote", "reliable", 0)
func release_query(request: int, installed: int) -> void:
	_on_release_query(request, installed)

func _on_release_query(_request: int, _installed: int) -> void:
	pass

@rpc("authority", "call_remote", "reliable", 0)
func release_offer(request: int, manifest: PackedByteArray, signature: PackedByteArray) -> void:
	_on_release_offer(request, manifest, signature)

func _on_release_offer(_request: int, _manifest: PackedByteArray, _signature: PackedByteArray) -> void:
	pass

@rpc("any_peer", "call_remote", "reliable", 0)
func release_download(request: int, version: int) -> void:
	_on_release_download(request, version)

func _on_release_download(_request: int, _version: int) -> void:
	pass

@rpc("authority", "call_remote", "reliable", 3)
func release_chunk(request: int, offset: int, data: PackedByteArray) -> void:
	_on_release_chunk(request, offset, data)

func _on_release_chunk(_request: int, _offset: int, _data: PackedByteArray) -> void:
	pass
