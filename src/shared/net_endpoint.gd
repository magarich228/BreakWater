extends Node

const SNAPSHOT_CHUNK_SIZE := 1240
const SNAPSHOT_MAX_SIZE := 16384

# Both endpoints expose the same RPC table at the same scene path.
@rpc("any_peer", "call_remote", "reliable", 0)
func directory_request() -> void:
	_on_directory_request()

func _on_directory_request() -> void:
	pass

@rpc("any_peer", "call_remote", "reliable", 0)
func room_request(action: int, code: String, fill: int, seconds: int, allowed: int, selected_map: int) -> void:
	_on_room_request(action, code, fill, seconds, allowed, selected_map)

func _on_room_request(_action: int, _code: String, _fill: int, _seconds: int, _allowed: int, _selected_map: int) -> void:
	pass

@rpc("authority", "call_remote", "reliable", 0)
func room_reply(code: String, token: int, message: String, allowed: int, selected_map: int) -> void:
	_on_room_reply(code, token, message, allowed, selected_map)

func _on_room_reply(_code: String, _token: int, _message: String, _allowed: int, _selected_map: int) -> void:
	pass

@rpc("authority", "call_remote", "reliable", 0)
func receive_rooms(listings: Array) -> void:
	_on_receive_rooms(listings)

func _on_receive_rooms(_listings: Array) -> void:
	pass

@rpc("any_peer", "call_remote", "reliable", 0)
func deploy_request(token: int, life: int, kit: Array, team: int, spawn_choice: int) -> void:
	_on_deploy_request(token, life, kit, team, spawn_choice)

func _on_deploy_request(_token: int, _life: int, _kit: Array, _team: int, _spawn_choice: int) -> void:
	pass

@rpc("any_peer", "call_remote", "reliable", 0)
func interact_request(token: int, look: Vector2) -> void:
	_on_interact_request(token, look)

func _on_interact_request(_token: int, _look: Vector2) -> void:
	pass

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func receive_input(token: int, packet: PackedByteArray) -> void:
	_on_receive_input(token, packet)

func _on_receive_input(_token: int, _packet: PackedByteArray) -> void:
	pass

@rpc("authority", "call_remote", "unreliable", 2)
func receive_snapshot_part(token: int, header: PackedInt32Array, part: PackedByteArray) -> void:
	_on_receive_snapshot_part(token, header, part)

func _on_receive_snapshot_part(_token: int, _header: PackedInt32Array, _part: PackedByteArray) -> void:
	pass

@rpc("authority", "call_remote", "reliable", 0)
func combat_feedback(token: int, kind: int, heading: float, damages: int) -> void:
	_on_combat_feedback(token, kind, heading, damages)

func _on_combat_feedback(_token: int, _kind: int, _heading: float, _damages: int) -> void:
	pass

@rpc("authority", "call_remote", "reliable", 0)
func elimination(token: int, entry: Array) -> void:
	_on_elimination(token, entry)

func _on_elimination(_token: int, _entry: Array) -> void:
	pass
