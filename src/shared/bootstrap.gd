extends Node

func _ready() -> void:
	var server := "--server" in OS.get_cmdline_user_args()
	var script: Script = load("res://src/server/game_server.gd" if server else "res://src/client/game_client.gd")
	var session := script.new() as Node
	session.name = "Session"
	add_child(session)
