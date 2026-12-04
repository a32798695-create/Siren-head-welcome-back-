extends Control
## Boot screen (scenes/boot.tscn, the main scene).
##
## Black screen with a small distressed title. On the first launch the Audio
## autoload synthesises every sound (a few seconds); a slim progress bar bound
## to Audio.get_progress() then explains the wait. Later launches load the
## cache instantly: the title is still shown for at least MIN_TITLE_TIME so the
## start never looks like a glitch. Continues to the main menu once
## Audio.is_ready().

const MIN_TITLE_TIME := 0.8
## The progress UI only appears if the audio is still not ready after this.
const PROGRESS_DELAY := 0.35

var _time: float = 0.0
var _done: bool = false
var _title: UITitleText
var _progress_box: VBoxContainer
var _bar: ProgressBar
var _status: Label


func _ready() -> void:
	theme = UIStyle.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()


func _process(delta: float) -> void:
	_time += delta
	var audio_ready := Audio.is_ready()
	if not audio_ready and _time >= PROGRESS_DELAY and not _progress_box.visible:
		_progress_box.visible = true
		_progress_box.modulate.a = 0.0
		create_tween().tween_property(_progress_box, "modulate:a", 1.0, 0.4)
	if _progress_box.visible:
		_bar.value = Audio.get_progress() if not audio_ready else 1.0
	_title.modulate.a = minf(1.0, _time / 0.5)
	if audio_ready and _time >= MIN_TITLE_TIME and not _done:
		_done = true
		if _progress_box.visible:
			_status.text = "Ready"
		Game.goto_main_menu()


func _build() -> void:
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(black)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 22)
	center.add_child(column)

	_title = UITitleText.new()
	_title.text = "SIREN HEAD: WELCOME BACK"
	_title.font_size = 46
	_title.tracking = 3
	_title.glow_size = 10
	_title.outline_size = 3
	_title.erosion = 0.3
	_title.seed_value = 1.7
	_title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_title.modulate.a = 0.0
	column.add_child(_title)

	_progress_box = VBoxContainer.new()
	_progress_box.add_theme_constant_override("separation", 10)
	_progress_box.visible = false
	column.add_child(_progress_box)

	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(420.0, 4.0)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(UIStyle.BONE, 0.08)
	bg.set_corner_radius_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UIStyle.RUST_BRIGHT
	fill.set_corner_radius_all(2)
	_bar.add_theme_stylebox_override("background", bg)
	_bar.add_theme_stylebox_override("fill", fill)
	_progress_box.add_child(_bar)

	_status = Label.new()
	_status.text = "Synthesizing audio…  (first launch only)"
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(), 2))
	_status.add_theme_font_size_override("font_size", 16)
	_status.add_theme_color_override("font_color", UIStyle.BONE_FAINT)
	_progress_box.add_child(_status)
