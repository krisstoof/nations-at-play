extends SceneTree

const CERTIFICATE_BUNDLE := "res://third_party/certifi/cacert.pem"

var passed := 0
var failed := 0


func _initialize() -> void:
	var configured_bundle: String = ProjectSettings.get_setting_with_override(
		"network/tls/certificate_bundle_override"
	)
	if OS.get_name() == "Windows":
		_check(configured_bundle == CERTIFICATE_BUNDLE, "Windows uses the bundled CA certificates")
	else:
		_check(configured_bundle.is_empty(), "other platforms keep their system CA store")

	_check(FileAccess.file_exists(CERTIFICATE_BUNDLE), "CA certificate bundle exists")
	var bundle := FileAccess.open(CERTIFICATE_BUNDLE, FileAccess.READ)
	_check(bundle != null, "CA certificate bundle is readable")
	if bundle != null:
		var contents := bundle.get_as_text()
		_check(contents.count("-----BEGIN CERTIFICATE-----") >= 50, "CA bundle contains trusted roots")
		bundle.close()

	print("Certificate bundle tests: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)
