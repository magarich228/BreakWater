extends SceneTree

const Manifest = preload("res://src/shared/update_manifest.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 4:
		quit(1)
		return
	var private_key := args[0].path_join("publisher-private.pem")
	var public_key := args[2].path_join("update-public.pem")
	var crypto := Crypto.new()
	var key := CryptoKey.new()
	if FileAccess.file_exists(private_key):
		if key.load(private_key) != OK:
			quit(1)
			return
	else:
		key = crypto.generate_rsa(3072)
		if key == null or key.save(private_key) != OK:
			quit(1)
			return
	var zip := FileAccess.open(args[1], FileAccess.READ)
	if zip == null or zip.get_length() > Manifest.MAX_BYTES or key.save(public_key, true) != OK:
		quit(1)
		return
	var manifest := "breakwater-client-windows-v1\n%s\n%d\n%s\n" % [args[3], zip.get_length(), FileAccess.get_sha256(args[1])]
	var raw := manifest.to_ascii_buffer()
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(raw)
	var signature := crypto.sign(HashingContext.HASH_SHA256, hash.finish(), key)
	var text_file := FileAccess.open(args[2].path_join("manifest.bin"), FileAccess.WRITE)
	var sign_file := FileAccess.open(args[2].path_join("manifest.sig"), FileAccess.WRITE)
	if signature.size() != 384 or text_file == null or sign_file == null:
		quit(1)
		return
	var written := text_file.store_buffer(raw) and sign_file.store_buffer(signature)
	text_file.close()
	sign_file.close()
	quit(0 if written else 1)
