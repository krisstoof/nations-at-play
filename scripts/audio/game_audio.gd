extends Node

const TITLE := preload("res://assets/audio/meridian.ogg")
const CAMPAIGN := [
	preload("res://assets/audio/cabinet.ogg"),
	preload("res://assets/audio/accord.ogg"),
]
const EFFECTS := {
	&"select": preload("res://assets/audio/ui_select.wav"),
	&"confirm": preload("res://assets/audio/decision_confirm.wav"),
	&"cancel": preload("res://assets/audio/ui_cancel.wav"),
	&"report": preload("res://assets/audio/report_open.wav"),
	&"start": preload("res://assets/audio/investment_start.wav"),
	&"complete": preload("res://assets/audio/investment_complete.wav"),
}

# Headless tools have no audio output. Integration tests opt into the dummy mixer.
var playback_enabled := DisplayServer.get_name() != "headless"
var title := AudioStreamPlayer.new()
var campaign := AudioStreamPlayer.new()
var interface_sound := AudioStreamPlayer.new()
var notification := AudioStreamPlayer.new()
var _in_campaign := false
var _track := 0
var _gain := 0.0
var _blend := 0.0
var _fade: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for player in [title, campaign, interface_sound, notification]:
		add_child(player)
	title.stream = TITLE
	title.finished.connect(title.play)
	campaign.finished.connect(_advance_playlist)


func configure(settings: Dictionary) -> void:
	_gain = settings.music / 100.0
	_mix(_blend)
	interface_sound.volume_linear = settings.effects / 100.0
	notification.volume_linear = interface_sound.volume_linear


func set_campaign(active: bool) -> void:
	if not playback_enabled:
		return
	if active == _in_campaign and (title.playing or campaign.playing):
		return
	_in_campaign = active
	if _fade:
		_fade.kill()
	var incoming := campaign if active else title
	var outgoing := title if active else campaign
	if not incoming.playing:
		if active:
			_track = 0
			campaign.stream = CAMPAIGN[_track]
		incoming.play()
	_fade = create_tween()
	_fade.tween_method(_mix, _blend, 1.0 if active else 0.0, 1.2)
	_fade.tween_callback(outgoing.stop)


func _mix(blend: float) -> void:
	_blend = blend
	title.volume_linear = _gain * (1.0 - blend)
	campaign.volume_linear = _gain * blend


func _advance_playlist() -> void:
	if _in_campaign:
		_track = (_track + 1) % CAMPAIGN.size()
		campaign.stream = CAMPAIGN[_track]
		campaign.play()


func play_effect(cue: StringName) -> void:
	var player := notification if cue in [&"start", &"complete"] else interface_sound
	if not playback_enabled or is_zero_approx(player.volume_linear):
		return
	# Simultaneous completions should sound like a single notification.
	if cue == &"complete" and player.playing and player.stream == EFFECTS[cue]:
		return
	player.stream = EFFECTS[cue]
	player.play()


func stop_all() -> void:
	playback_enabled = false
	if _fade:
		_fade.kill()
	for player in [title, campaign, interface_sound, notification]:
		player.stop()


func _exit_tree() -> void:
	stop_all()
