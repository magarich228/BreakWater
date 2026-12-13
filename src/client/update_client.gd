extends "res://src/shared/update_endpoint.gd"

signal progress_changed(message: String)
signal check_finished(message: String)

var engine := ProjectSettings.globalize_path("res://").path_join("../engine").simplify_path()
var installed := Manifest.version_at("res://")
var request := 0
var deadline := 0
var release := {}
var received := 0
var session_address := ""
var session_port := 0
var directory := ""
var package: FileAccess
var last_progress := -100

func check_server(address: String, port: int) -> void:
	cancel()
	if not OS.has_feature("windows") or installed <= 0 or not FileAccess.file_exists(engine.path_join("update-public.pem")):
		check_finished.emit("Подключено к серверу")
		return
	session_address = address
	session_port = port
	request = randi_range(1, 2147483647)
	deadline = Time.get_ticks_msec() + 3000
	progress_changed.emit("Проверяем обновления…")
	release_query.rpc_id(1, request, installed)

func _process(_delta: float) -> void:
	if request == 0 or Time.get_ticks_msec() < deadline:
		return
	var message := "Подключено к серверу" if release.is_empty() else "Обновление не скачалось. Можно переподключиться и повторить"
	finish(message)

func _on_release_offer(id: int, raw: PackedByteArray, signature: PackedByteArray) -> void:
	if request == 0 or id != request or not release.is_empty():
		return
	var offered := Manifest.parse(raw)
	if (raw.is_empty() and signature.is_empty()) or (not offered.is_empty() and offered.version <= installed):
		finish("Подключено к серверу")
		return
	if offered.is_empty() or not Manifest.verify(raw, signature, engine.path_join("update-public.pem")):
		finish("Обновление сервера подписано неизвестным ключом или повреждено")
		return
	var slug := Crypto.new().generate_random_bytes(16).hex_encode()
	directory = engine.path_join("../.update").simplify_path().path_join(slug)
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		finish("Не удалось создать папку для обновления")
		return
	if not write_file("manifest.bin", raw) or not write_file("manifest.sig", signature):
		finish("Не удалось сохранить данные обновления")
		return
	package = FileAccess.open(directory.path_join("package.zip"), FileAccess.WRITE)
	if package == null:
		finish("Не удалось начать запись обновления")
		return
	release = offered
	deadline = Time.get_ticks_msec() + 25000
	progress_changed.emit("Скачиваем обновление · 0%")
	release_download.rpc_id(1, request, release.version)

func _on_release_chunk(id: int, offset: int, data: PackedByteArray) -> void:
	if request == 0 or id != request or package == null:
		return
	if offset != received or data.is_empty() or data.size() > CHUNK or received + data.size() > release.size:
		finish("Сервер прислал неполный пакет обновления")
		return
	if not package.store_buffer(data):
		finish("Ошибка записи пакета обновления")
		return
	received += data.size()
	deadline = Time.get_ticks_msec() + 15000
	var percent := int(received * 100.0 / float(release.size))
	if percent >= last_progress + 5:
		last_progress = percent
		progress_changed.emit("Скачиваем обновление · %d%%" % percent)
	if received == release.size:
		install()

func install() -> void:
	package.close()
	package = null
	progress_changed.emit("Проверяем и устанавливаем обновление…")
	if FileAccess.get_sha256(directory.path_join("package.zip")) != release.digest:
		finish("Скачанное обновление повреждено")
		return
	var reconnect := JSON.stringify({address = session_address, port = session_port}).to_utf8_buffer()
	if not write_file("reconnect.json", reconnect):
		finish("Не удалось сохранить адрес для переподключения")
		return
	var shell := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
	var process := OS.create_process(shell, PackedStringArray(["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden",
		"-ExecutionPolicy", "Bypass", "-File", engine.path_join("client-update.ps1"),
		"-Mode", "Install", "-RequestId", directory.get_file(), "-ParentId", str(OS.get_process_id())]))
	if process <= 0:
		finish("Не удалось запустить установщик обновления")
		return
	directory = ""
	request = 0
	get_tree().quit()

func write_file(name: String, data: PackedByteArray) -> bool:
	var file := FileAccess.open(directory.path_join(name), FileAccess.WRITE)
	return file != null and file.store_buffer(data)

func reconnect_after_update() -> Dictionary:
	for arg: String in OS.get_cmdline_user_args():
		if not arg.begins_with("--updated="):
			continue
		var id := arg.trim_prefix("--updated=")
		if id.length() != 32 or id.hex_decode().size() != 16:
			return {}
		var staged := engine.path_join("../.update").simplify_path().path_join(id)
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(staged.path_join("reconnect.json")))
		var started := FileAccess.open(staged.path_join("started.ok"), FileAccess.WRITE)
		if started != null:
			started.close()
		if parsed is Dictionary:
			return parsed
	return {}

func launch_message() -> String:
	var path := engine.path_join("update-failed.txt")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		return "Обновление не установилось. Запущена предыдущая версия"
	return ""

func finish(message: String) -> void:
	cancel()
	check_finished.emit(message)

func cancel() -> void:
	if package != null:
		package.close()
		package = null
	if not directory.is_empty():
		for file in ["manifest.bin", "manifest.sig", "package.zip", "reconnect.json"]:
			DirAccess.remove_absolute(directory.path_join(file))
		DirAccess.remove_absolute(directory)
	request = 0
	received = 0
	last_progress = -100
	directory = ""
	release = {}
