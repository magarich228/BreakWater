extends SceneTree

const Manifest = preload("res://update_manifest.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0].length() != 32 or args[0].hex_decode().size() != 16:
		quit(1)
		return
	var run_dir := ProjectSettings.globalize_path("res://").path_join("../.update").simplify_path().path_join(args[0])
	var raw := FileAccess.get_file_as_bytes(run_dir.path_join("manifest.bin"))
	var signature := FileAccess.get_file_as_bytes(run_dir.path_join("manifest.sig"))
	var release := Manifest.parse(raw)
	var package := run_dir.path_join("package.zip")
	var file := FileAccess.open(package, FileAccess.READ)
	var verified := not release.is_empty() and Manifest.verify(raw, signature, "res://update-public.pem")
	verified = verified and file != null and file.get_length() == release.size and FileAccess.get_sha256(package) == release.digest
	quit(0 if verified else 1)
