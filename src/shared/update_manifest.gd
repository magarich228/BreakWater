extends RefCounted

const MAX_BYTES := 64 * 1024 * 1024
const FILE := "release.version"

static func version_at(directory: String) -> int:
	return int(FileAccess.get_file_as_string(directory.path_join(FILE)).strip_edges())

static func parse(raw: PackedByteArray) -> Dictionary:
	if raw.is_empty() or raw.size() > 350:
		return {}
	var fields := raw.get_string_from_ascii().split("\n", false)
	if fields.size() != 4 or fields[0] != "breakwater-client-windows-v1":
		return {}
	var version := int(fields[1])
	var size := int(fields[2])
	var digest := fields[3]
	if str(version) != fields[1] or version <= 0 or str(size) != fields[2] or size <= 0 or size > MAX_BYTES:
		return {}
	if digest.length() != 64 or digest.hex_decode().size() != 32:
		return {}
	return {version = version, size = size, digest = digest}

static func verify(raw: PackedByteArray, signature: PackedByteArray, public_key_path: String) -> bool:
	if signature.size() != 384:
		return false
	var key := CryptoKey.new()
	if key.load(public_key_path, true) != OK:
		return false
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(raw)
	return Crypto.new().verify(HashingContext.HASH_SHA256, hash.finish(), signature, key)
