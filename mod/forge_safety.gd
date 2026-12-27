extends CanvasLayer
## GEARSMITH 强化保护：可分别关闭王座强化失败时的「降级」与「归零」。
## 按 F8 打开设置面板，设置保存在 user://forge_safety/config.cfg。

const TARGET := "res://scripts/data/ashen_forge.gd"
const CONFIG := "user://forge_safety/config.cfg"
const FONT := "res://assets/fonts/fusion-pixel-12px-proportional-zh_hans.ttf"
const HOTKEY := KEY_F8

var no_drop := true
var no_shatter := true

var _script: Script = null # 一直持有引用，静态变量才不会随脚本卸载而重置
var _drop_default := 0.0
var _shatter_default := 0.0
var _panel: PanelContainer = null
var _mouse_before := Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) == OK:
		no_drop = bool(cfg.get_value("forge", "no_drop", no_drop))
		no_shatter = bool(cfg.get_value("forge", "no_shatter", no_shatter))
	else:
		_save()


## 等游戏自己加载完锻造脚本再改，避免打乱它的启动顺序。
func _process(_delta: float) -> void:
	if not ResourceLoader.has_cached(TARGET):
		return
	set_process(false)
	_script = load(TARGET)
	var drop: Variant = _script.get("DROP")
	var shatter: Variant = _script.get("SHATTER")
	if not (drop is float and shatter is float):
		_script = null
		push_error("[ForgeSafety] 游戏更新后找不到 DROP / SHATTER，mod 未生效")
		return
	_drop_default = drop
	_shatter_default = shatter
	_apply()


func _apply() -> void:
	if _script == null:
		return
	_script.set("DROP", 0.0 if no_drop else _drop_default)
	_script.set("SHATTER", 0.0 if no_shatter else _shatter_default)
	print("[ForgeSafety] DROP=%s SHATTER=%s" % [_script.get("DROP"), _script.get("SHATTER")])


func _save() -> void:
	DirAccess.make_dir_recursive_absolute(CONFIG.get_base_dir())
	var cfg := ConfigFile.new()
	cfg.set_value("forge", "no_drop", no_drop)
	cfg.set_value("forge", "no_shatter", no_shatter)
	var err := cfg.save(CONFIG)
	if err != OK:
		push_error("[ForgeSafety] 设置保存失败：%s" % error_string(err))


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == HOTKEY or (_panel != null and event.keycode == KEY_ESCAPE):
			_toggle_panel()
			get_viewport().set_input_as_handled()


func _toggle_panel() -> void:
	if _panel != null:
		_panel.queue_free()
		_panel = null
		Input.mouse_mode = _mouse_before
		return
	_mouse_before = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_panel = PanelContainer.new()
	var theme := Theme.new()
	if ResourceLoader.exists(FONT):
		theme.default_font = load(FONT)
	theme.default_font_size = 12
	_panel.theme = theme
	var box := VBoxContainer.new()
	_panel.add_child(box)
	var title := Label.new()
	title.text = "强化保护（F8 关闭）"
	box.add_child(title)
	_add_switch(box, "失败不降级", no_drop, func(on: bool) -> void: no_drop = on)
	_add_switch(box, "失败不归零", no_shatter, func(on: bool) -> void: no_shatter = on)
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH


func _add_switch(box: Container, text: String, on: bool, change: Callable) -> void:
	var button := CheckButton.new()
	button.text = text
	button.button_pressed = on
	button.toggled.connect(func(value: bool) -> void:
		change.call(value)
		_apply()
		_save())
	box.add_child(button)
