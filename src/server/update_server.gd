extends "res://src/shared/update_endpoint.gd"

const CHUNKS_PER_PEER := 10
const CHUNKS_PER_TICK := 36
var manifest: PackedByteArray
var signature: PackedByteArray
var release := {}
var payload: PackedByteArray
var offers := {}
var transfers := {}
var cursor := 0

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_peer_left)
	var directory := ProjectSettings.globalize_path("res://").path_join("../updates").simplify_path()
	manifest = FileAccess.get_file_as_bytes(directory.path_join("manifest.bin"))
	signature = FileAccess.get_file_as_bytes(directory.path_join("manifest.sig"))
	release = Manifest.parse(manifest)
	if not release.is_empty():
		var file := FileAccess.open(directory.path_join("client.zip"), FileAccess.READ)
		if file != null and file.get_length() == release.size and FileAccess.get_sha256(file.get_path()) == release.digest:
			payload = file.get_buffer(release.size)
			print("Breakwater client update available: %d" % int(release.version))

func _peer_left(id: int) -> void:
	offers.erase(id)
	transfers.erase(id)

func _on_release_query(request: int, installed: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	var now := Time.get_ticks_msec()
	if now - int(offers.get(peer, [0, -2000])[1]) < 1000:
		return
	offers[peer] = [request, now]
	if not payload.is_empty() and installed < release.version:
		release_offer.rpc_id(peer, request, manifest, signature)
	else:
		release_offer.rpc_id(peer, request, PackedByteArray(), PackedByteArray())

func _on_release_download(request: int, version: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if payload.is_empty() or version != release.version or not offers.has(peer) or offers[peer][0] != request:
		return
	if transfers.has(peer):
		return
	transfers[peer] = [request, 0]
	offers.erase(peer)

func _physics_process(_delta: float) -> void:
	if transfers.is_empty():
		return
	var peers := transfers.keys()
	var budget := CHUNKS_PER_TICK
	var served := 0
	while served < peers.size() and budget > 0:
		var peer: int = peers[posmod(cursor + served, peers.size())]
		var transfer: Array = transfers[peer]
		var offset: int = transfer[1]
		for index in range(mini(CHUNKS_PER_PEER, budget)):
			var end := mini(offset + CHUNK, payload.size())
			release_chunk.rpc_id(peer, transfer[0], offset, payload.slice(offset, end))
			offset = end
			budget -= 1
			if offset == payload.size():
				transfers.erase(peer)
				break
		transfer[1] = offset
		served += 1
	cursor += served
