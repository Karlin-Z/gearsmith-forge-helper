extends CanvasLayer
## GEARSMITH 词条概率：在强化界面列出下一级（或重抽）可能出现的词条和概率。
## F9 显示 / 隐藏；手柄按 R3，三选一时按 L3，右摇杆滚动列表。局内锻造在状态副本上反复调用游戏自己的抽取函数统计，
## 不改动存档、随机数和图鉴；尖塔装备按词条权重直接计算。

const CONFIG := "user://forge_safety/odds.cfg"
const FONT := "res://assets/fonts/fusion-pixel-12px-proportional-zh_hans.ttf"
const HOTKEY := KEY_F9
const PAD := "res://scripts/core/gamepad_input.gd"
const STICK_SPEED := 420.0 ## 右摇杆推满时每秒滚动的像素
const SIM_STATE := "user://forge_safety/forge_odds_state.gd"
const EXPLAIN := "user://forge_safety/forge_explain.gd"
const D := "res://scripts/data/"
const FORGE_PAGE := "res://scripts/ui/pages/forge_page.gd"
const SPIRE_PAGE := "res://scripts/spire/spire_forge_ui.gd"
const SMITH_PAGE := "res://scripts/ui/panels/smith_panel.gd"
const CHOICE_UI := "res://scripts/ui/forge/forge_choice.gd" ## 三选一；锻造页、锻造房、奖励和转盘都会弹出它
const OFFER_UI := "res://scripts/ui/panels/offer_panel.gd" ## 关卡奖励；只处理选符文的那种
const PLACE := D + "rune_place.gd"
const SLOTS := D + "rune_slots.gd"
const RUNS := 3000 ## 模拟次数
const RUNS_RUNE := 500 ## 符文抽一次约 10 毫秒，次数少一些，误差最多约 ±4%
const BUDGET_USEC := 4000 ## 每帧最多占用的时间
const SHOW_MAX := 60
const HINT_AT := Vector2(82, 486)
const HINT_OFFER := Vector2(24, 470) ## 奖励界面底部有一排按钮，往上挪
const AREA := Rect2(652, 52, 292, 342) ## 与锻造页右侧属性栏重合
## 抽取时会被改写的字段，每次模拟前还原
const VOLATILE := ["rune_last", "rune_picks", "rune_plan", "rune_foreign_misses", "run_new_runes", "rune_shown",
	"rune_opened", "rune_fresh", "rune_pity", "forge_size_seen", "school_offer", "school_pool", "luck", "pending_choice"]

var shown := true
var peek := false ## 三选一时面板会挡住卡片，默认收起，按 F9 临时展开
var _page: Control = null ## 当前显示在最上面的界面
var _pages: Array = [] ## 打开过的界面，后打开的在后
var _spire := false
var _panel: PanelContainer
var _hint: Label
var _held := false
var _title: Label
var _title_raw := ""
var _pad: Script
var _pad_node: Node
var _scroll := 0.0
var _list: RichTextLabel
var _key := 0
var _check := 0.0
var _redraw := 0.0

# 当前模拟
var _sim: RefCounted = null
var _sim_item := {}
var _sim_mode := "" # "" 表示没有任务；next / reroll
var _sim_level := 0
var _base := {}
var _rng := RandomNumberGenerator.new()
var _done := 0
var _runs := RUNS
var _hits := {} # id -> 次数
var _gifts := {}
var _station := {} ## 正在模拟的奖励，空表示强化
var _main := "" ## 能“只刷本流派”时是当前主流派，否则为空
var _left: Array = [] ## 本流派还没出过、也没拥有的符文
var _keep_hits := {} ## 只刷本流派时本流派符文的次数
var _keep_other := 0 ## 只刷本流派时别的流派补了几张
var _samples := {} # id -> 选项，用来取名字和说明


func _ready() -> void:
	layer = 120
	_pad = load(PAD)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) == OK:
		shown = bool(cfg.get_value("odds", "shown", true))
	get_tree().node_added.connect(_on_node_added)
	_build()


func _on_node_added(node: Node) -> void:
	if node.get_script() == _pad:
		_pad_node = node
	if not node is Control or node.get_script() == null:
		return
	var path: String = node.get_script().resource_path
	if path in [FORGE_PAGE, SPIRE_PAGE, SMITH_PAGE, CHOICE_UI, OFFER_UI]:
		_pages.erase(node)
		_pages.append(node)


func _path_of(page: Control) -> String:
	return page.get_script().resource_path


## 后打开的盖在上面，取最后一个看得见的。
func _find_page() -> void:
	_pages = _pages.filter(func(p): return is_instance_valid(p) and not p.is_queued_for_deletion())
	var top: Control = null
	for page in _pages:
		if page.is_inside_tree() and page.is_visible_in_tree() and (_path_of(page) != OFFER_UI or _rune_offer(page)):
			top = page
	if top != _page:
		_page = top
		_spire = top != null and _path_of(top) == SPIRE_PAGE
		_key = 0


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.visible = false
	var theme := Theme.new()
	if ResourceLoader.exists(FONT):
		theme.default_font = load(FONT)
	theme.default_font_size = 12
	_panel.theme = theme
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.07, 0.06, 0.08, 0.97)
	back.border_color = Color("8a6a3c")
	back.set_border_width_all(1)
	back.set_content_margin_all(8)
	_panel.add_theme_stylebox_override("panel", back)
	var box := VBoxContainer.new()
	_panel.add_child(box)
	_title = Label.new()
	_title.add_theme_color_override("font_color", Color("ffd84a"))
	box.add_child(_title)
	_list = RichTextLabel.new()
	_list.bbcode_enabled = true
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.focus_mode = Control.FOCUS_NONE
	box.add_child(_list)
	add_child(_panel)
	_hint = Label.new()
	_hint.theme = theme
	_hint.add_theme_color_override("font_color", Color("ffd84a"))
	_hint.visible = false
	add_child(_hint)


## 用轮询而不是 _input：选卡界面会先吃掉按键。
func _poll_hotkey() -> void:
	var down := Input.is_key_pressed(HOTKEY) or _pad_down()
	var hit := down and not _held
	_held = down
	if not hit or not _page_open():
		return
	_key = 0
	if _choosing():
		peek = not peek
		return
	shown = not shown
	var cfg := ConfigFile.new()
	cfg.set_value("odds", "shown", shown)
	DirAccess.make_dir_recursive_absolute(CONFIG.get_base_dir())
	cfg.save(CONFIG)


## R3 在三选一里等于重抽，L3 在强化页是锁定装备，所以两种场合各用空闲的那个。
func _pad_button() -> int:
	return JOY_BUTTON_LEFT_STICK if _choosing() else JOY_BUTTON_RIGHT_STICK


func _pad_down() -> bool:
	if not _page_open():
		return false
	return is_instance_valid(_pad_node) and _pad_node._held.has(_pad_button())


func _key_name() -> String:
	if not _pad.active:
		return "F9"
	return "L3" if _page_open() and _choosing() else "R3"


func _set_title(text: String) -> void:
	_title_raw = text
	_title.text = text.format({"key": _key_name()})


func _stick_scroll(delta: float) -> void:
	var bar := _list.get_v_scroll_bar()
	var y: float = _pad.aim_vector().y
	if absf(y) < 0.2 or bar.max_value <= bar.page:
		_scroll = 0.0
		return
	_scroll += y * STICK_SPEED * delta
	var step := int(_scroll)
	_scroll -= step
	bar.value += step
	# 尖塔页左侧列表也用右摇杆，预先抵消它这一帧的滚动，免得两边一起动
	if _spire and _page.get("_sc") != null:
		_page._sc._acc = -y * _page._sc.STICK_ROWS * delta


## 正在选符文的奖励界面；收起、选定之后不算
func _rune_offer(page: Control) -> bool:
	return page.get("state") != null and page.get("station") is Dictionary and str(page.station.get("kind", "")) == "relic" \
		and not page.station.get("used", false) and not page.get("_picking") and page.get("_cards") != null and page._cards.visible


func _choosing() -> bool:
	if _path_of(_page) == OFFER_UI:
		return true
	return _path_of(_page) == CHOICE_UI and _page.get("state") != null and not _page.state.pending_choice.is_empty()


func _page_open() -> bool:
	if not is_instance_valid(_page) or not _page.is_inside_tree() or not _page.is_visible_in_tree():
		return false
	# 选项已经抽好、卡片还没弹出来的空档不显示
	return _spire or _choosing() or (_path_of(_page) != CHOICE_UI and _page.get("state") != null and _page.state.pending_choice.is_empty())


## 现在要强化的装备；锻造房里鼠标指着哪件就看哪件，敲完以后不再显示。
func _next_target() -> Dictionary:
	if _path_of(_page) != SMITH_PAGE:
		return _page.forge_target()
	if int(_page.struck_uid) != 0:
		return {}
	return _page.state.item(int(_page.hovered_uid) if int(_page.hovered_uid) != 0 else int(_page.selected_uid))


func _process(delta: float) -> void:
	_find_page()
	_poll_hotkey()
	var open := _page_open()
	var choosing := open and _choosing()
	if not choosing:
		peek = false
	_hint.visible = choosing and not peek
	if _hint.visible:
		_hint.text = _key_name() + " 重抽概率"
		var at: Transform2D = _page.get_global_transform_with_canvas()
		_hint.position = at * (HINT_OFFER if _path_of(_page) == OFFER_UI else HINT_AT)
		_hint.scale = at.get_scale()
	if not open or not (peek if choosing else shown):
		_panel.visible = false
		_drop()
		_key = 0
		return
	if _title.text != _title_raw.format({"key": _key_name()}):
		_set_title(_title_raw)
	if _panel.visible:
		_stick_scroll(delta)
	_check -= delta
	if _check <= 0.0 or _key == 0:
		_check = 0.2
		_refresh()
	if _sim_mode != "" and _done < _runs:
		var until := Time.get_ticks_usec() + BUDGET_USEC
		while _done < _runs and Time.get_ticks_usec() < until:
			if not _run_once():
				_message(_title_raw, "不能再重抽")
				_drop()
				return
			_done += 1
		_redraw -= delta
		if _redraw <= 0.0 or _done >= _runs:
			_redraw = 0.4
			_show_sim()


func _drop() -> void:
	_sim = null
	_sim_item = {}
	_sim_mode = ""


func _message(title: String, text: String) -> void:
	_set_title(title)
	_list.text = "[color=#a8a094]%s[/color]" % text


func _refresh() -> void:
	var at: Transform2D = _page.get_global_transform_with_canvas()
	_panel.position = at * AREA.position
	_panel.scale = at.get_scale()
	_panel.size = AREA.size
	if _spire:
		_refresh_spire()
	elif _path_of(_page) == OFFER_UI:
		_refresh_offer()
	else:
		_refresh_forge()


# ---------------- 关卡奖励 ----------------

func _refresh_offer() -> void:
	var state: RefCounted = _page.state
	var key := hash([_page.station.offers, _page.station.get("locked", []), _page.station.get("rerolls", 0), state.equipped, state.gems, state.school_offer])
	key = 1 if key == 0 else key
	if key == _key:
		return
	_key = key
	_drop()
	_panel.visible = true
	_set_title("重抽概率（{key} 隐藏）")
	_station = {}
	for f in ["kind", "stage", "rerolls", "offers", "seen", "plan", "locked"]:
		if _page.station.has(f):
			_station[f] = _copy(_page.station[f])
	_sim = clone_state(state)
	_sim.rng = _rng
	_sim.gold = 999999 # 金币不够也能先看概率
	_sim_mode = "offer"
	_base = {}
	for f in VOLATILE:
		_base[f] = _copy(_sim.get(f))
	_runs = RUNS_RUNE
	_clear_counts()
	if _page.has_method("keep_open") and _page.keep_open():
		_find_school()
		if _main != "":
			_runs *= 2


func _run_offer() -> bool:
	var keep := _main != "" and _done % 2 == 0
	var trial: Dictionary = _station.duplicate(true)
	if not load(D + "school_pool.gd").reroll_relic(_sim, trial, "keep" if keep else ""):
		return false
	_sim.gold = 999999
	var offers: Array = trial.offers.filter(func(o): return o.has("rune"))
	var locked: Array = load(SLOTS).locked_of(_station, offers.size())
	_count_runes(range(offers.size()).filter(func(i): return not i in locked).map(func(i): return offers[i]), keep)
	return true


func _seen_offers() -> Array:
	return _station.get("seen", _station.offers.filter(func(o): return o.has("rune")).map(func(o): return str(o.rune.key)))


# ---------------- 局内锻造 ----------------

func _refresh_forge() -> void:
	var state: RefCounted = _page.get("state")
	if state == null:
		_panel.visible = false
		return
	var choice: Dictionary = state.pending_choice
	var target: Dictionary = state.item(int(choice.get("uid", -1))) if not choice.is_empty() else _next_target()
	var key := hash([target, choice, state.equipped, state.gems, state.rune_picks, state.rune_foreign_misses, state.school_offer, state.throne])
	key = 1 if key == 0 else key
	if key == _key:
		return
	_key = key
	_drop()
	_panel.visible = not target.is_empty()
	if target.is_empty():
		return
	var top: int = load(D + "item_catalog.gd").MAX_LEVEL
	var level := int(target.get("level", 0)) + 1
	if not choice.is_empty():
		_start(state, target, "reroll", int(target.get("level", 0)))
		_set_title("重抽概率（{key} 隐藏）")
	elif level > top:
		_message("词条概率（{key} 隐藏）", "+%d 以上没有新词条" % top)
	elif state.throne > 0 and level <= load(D + "ashen_forge.gd").peak(target):
		_message("词条概率（{key} 隐藏）", "到过 +%d，不会重选词条" % level)
	else:
		_start(state, target, "next", level)
		_set_title("+%d %s（{key} 隐藏）" % [level, _kind_name(level)])


func _kind_name(level: int) -> String:
	var build: Script = load(D + "forge_build.gd")
	match build.step_kind(level):
		"base": return "基础改造"
		"evo": return {3: "刻印", 5: "特质", 7: "史诗", 10: "顶级词条"}.get(build.point_at(level), "词条")
	return "符文"


static func _copy(value: Variant) -> Variant:
	return value.duplicate(true) if value is Array or value is Dictionary else value


## 复制一份局内状态。modded = true 时游戏不会把看到的符文记进图鉴，run_log 为空时不写日志。
static func clone_state(from: RefCounted) -> RefCounted:
	var copy: RefCounted = load(SIM_STATE).new()
	for p in from.get_property_list():
		if not (int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) or str(p.name) in ["run_stats", "run_log", "_pool_once"]:
			continue
		var value: Variant = from.get(p.name)
		if value is RandomNumberGenerator:
			continue # 副本用自己的随机数
		copy.set(p.name, _copy(value))
	for m in from.get_meta_list():
		copy.set_meta(m, from.get_meta(m))
	copy.run_log = {}
	copy.modded = true
	return copy


func _start(state: RefCounted, target: Dictionary, mode: String, level: int) -> void:
	_sim = clone_state(state)
	_sim.rng = _rng
	_sim_item = _sim.item(int(target.uid))
	_station = {}
	_sim_mode = mode
	_sim_level = level
	if mode == "next":
		_sim_item.level = level
		_sim_item.erase("core")
		load(D + "forge_build.gd").sync_moves(_sim_item)
	_base = {}
	for f in VOLATILE:
		_base[f] = _copy(_sim.get(f))
	var kind := str(_sim.pending_choice.get("kind", "")) if mode == "reroll" else _kind_name(level)
	_runs = RUNS_RUNE if kind in ["rune", "符文"] else RUNS
	_clear_counts()
	if mode == "reroll" and kind == "rune" and _page.has_method("keep_open") and _page.keep_open():
		_find_school()
		if _main != "":
			_runs *= 2 # 两种重抽轮流模拟


func _clear_counts() -> void:
	_done = 0
	_main = ""
	_left = []
	_keep_hits = {}
	_keep_other = 0
	_hits = {}
	_gifts = {}
	_samples = {}
	_redraw = 0.0


## 找出主流派和它还能出的符文，排除条件与游戏的 forge_rune_offers 相同。
func _find_school() -> void:
	var rs: Script = load(SLOTS)
	if not rs.get_script_method_list().any(func(m): return m.name == "context"):
		return
	if _station.is_empty():
		_sim.forge_slot = _sim.slot_of(_sim_item)
		_sim.forge_level = int(_sim.pending_choice.point)
	var ctx: Dictionary = rs.context(_sim)
	_sim.forge_slot = ""
	_sim.forge_level = 0
	_main = str(ctx.get("main", ""))
	var gone: Array = _sim.owned_rune_keys()
	if _station.is_empty():
		gone.append_array(_forge()._forge_runes_seen(_sim))
		gone.append_array(load(D + "forge_build.gd").forge_runes(_sim_item).map(func(x): return str(x.key)))
	else:
		gone.append_array(_seen_offers())
	_left = ctx.whole.filter(func(k): return not k in gone and _in_school(str(k)))


func _in_school(key: String) -> bool:
	return _main in load(D + "crest_catalog.gd").RUNES.get(key, [])


func _run_once() -> bool:
	for f in VOLATILE:
		_sim.set(f, _copy(_base[f]))
	if not _station.is_empty():
		return _run_offer()
	var offers: Array = []
	var gifts: Array = []
	if _sim_mode == "reroll":
		# 基础改造和刻印等的重抽由装备种子决定，换种子才能得到概率
		if str(_base.pending_choice.kind) != "rune":
			_evo().evo(_sim_item).seed = _rng.randi()
		var keep := _main != "" and _done % 2 == 0
		if not _forge().reroll_forge(_sim, "keep" if keep else ""):
			return false
		offers = _sim.pending_choice.offers
		if str(_base.pending_choice.kind) == "rune": # 锁定的卡不会变，不算进概率
			var locked: Array = load(SLOTS).locked_of(_base.pending_choice, offers.size())
			offers = range(offers.size()).filter(func(i): return not i in locked).map(func(i): return _sim.pending_choice.offers[i])
			_count_runes(offers, keep)
			return true
	else:
		var build: Script = load(D + "forge_build.gd")
		match build.step_kind(_sim_level):
			"base":
				offers = load(D + "forge_mods.gd").offers(_sim_item, _rng)
			"evo":
				var point: int = build.point_at(_sim_level)
				if point == 10:
					offers = load(D + "item_catalog.gd").apex_offers(_sim_item, _rng)
				else:
					var melee: bool = load(D + "balance.gd").is_melee(_sim.weapon_kind())
					var made: Dictionary = _evo().choice(_sim_item, point, _rng, _sim.crest_weights(), _forge().inspiration_chance(_sim),
						_sim.luck, _sim.crest_counts().keys(), 0, [], melee)
					offers = made.offers
					gifts = made.gift
			_:
				offers = _forge().forge_rune_offers(_sim, _sim_item, _sim_level)
	_count(offers, _hits)
	_count(gifts, _gifts)
	return true


func _count_runes(offers: Array, keep: bool) -> void:
	if not keep:
		_count(offers, _hits)
		return
	var own := offers.filter(func(o): return _in_school(str(o.rune.key)))
	_count(own, _keep_hits)
	_keep_other += offers.size() - own.size()


func _evo() -> Script:
	return load(D + "gear_evolution.gd")


func _forge() -> Script:
	return load("res://scripts/core/game_state_forge.gd")


func _count(offers: Array, into: Dictionary) -> void:
	for o in offers:
		var id := offer_id(o)
		into[id] = int(into.get(id, 0)) + 1
		if not _samples.has(id):
			_samples[id] = o


static func offer_id(o: Dictionary) -> String:
	if o.get("rune") is Dictionary:
		return "rune:" + str(o.rune.key)
	return str(o.get("crest", o.get("id", "")))


## 返回 [名称, 说明]
func _describe(o: Dictionary) -> Array:
	if o.get("rune") is Dictionary:
		var gc: Script = load(D + "gem_catalog.gd")
		return [tr(gc.name_key(str(o.rune.key))), (gc.describe_short(str(o.rune.key), int(o.rune.get("level", 1))) as String).trim_suffix("。")]
	var id := str(o.get("id", ""))
	if o.has("evo"):
		var plain := {"evo": o.evo, "id": id}
		var text: String = _evo().offer_text(_sim_item, plain)
		return [_evo().offer_title(plain), text + "（×0.75~1.25）" if str(o.evo) == "inscription" else text]
	if o.has("crest"):
		return [tr(load(D + "crest_catalog.gd").name_key(str(o.crest))), ""]
	var fm: Script = load(D + "forge_mods.gd")
	if fm.is_mod(id):
		return [tr(fm.name_key(id)), fm.text(id)]
	var ic: Script = load(D + "item_catalog.gd")
	var spec: Dictionary = ic.affix_spec(id)
	if spec.get("element", false):
		return ["武器元素", "随机一种元素"]
	var high: String = ic.affix_text({"id": id, "value": spec.max})
	if is_equal_approx(float(spec.min), float(spec.max)):
		return ["", high]
	return ["", "%s（最低 %s）" % [high, str(spec.min)]]


func _show_sim() -> void:
	var text := "" if _done >= _runs else "[color=#a8a094]计算中 %d%%[/color]\n" % int(_done * 100.0 / _runs)
	if _main != "":
		text += _school_text()
		text += "\n[color=#ffd84a]换流派[/color]\n"
	text += _rows(_hits, _done / 2 if _main != "" else _done)
	if not _gifts.is_empty():
		text += "\n[color=#ffd84a]附送[/color]\n" + _rows(_gifts, _done)
	_set_text(text)


func _school_text() -> String:
	var title := str(load(D + "crest_catalog.gd").short_name(_main))
	var runs := (_done + 1) / 2
	var text := "[color=#ffd84a]本流派 · %s%s[/color]\n" % [title, "" if _left.is_empty() else " 剩 %d 种" % _left.size()]
	if _left.is_empty():
		return text + "[color=#ff8a6a]已刷完，再刷只出别的流派[/color]\n"
	text += _rows(_keep_hits, runs)
	var late: Array = _left.filter(func(k): return not _keep_hits.has("rune:" + str(k)))
	if _done >= _runs and not late.is_empty():
		var gc: Script = load(D + "gem_catalog.gd")
		text += "[color=#a8a094]之后才出：%s[/color]\n" % "、".join(late.map(func(k): return tr(gc.name_key(str(k)))))
	if runs > 0 and _keep_other > 0:
		text += "[color=#a8a094]每次约 %.1f 张别的流派[/color]\n" % (float(_keep_other) / runs)
	return text


func _rows(hits: Dictionary, runs: int) -> String:
	var ids := hits.keys()
	ids.sort_custom(func(a, b): return hits[a] > hits[b] if hits[a] != hits[b] else str(a) < str(b))
	var out := ""
	for i in mini(ids.size(), SHOW_MAX):
		var sample: Dictionary = _samples[ids[i]]
		var words := _describe(sample)
		var real := _real(sample)
		out += _row(float(hits[ids[i]]) / maxi(1, runs), words[0], words[1], real)
	if ids.size() > SHOW_MAX:
		out += "[color=#a8a094]另 %d+ 种，各 ≤%.1f%%[/color]\n" % [ids.size() - SHOW_MAX, 100.0 * hits[ids[SHOW_MAX]] / maxi(1, runs)]
	return out


## 实际效果按“现在这件装备”计算；附送和掷值的词条用样本里的数值。
func _real(o: Dictionary) -> String:
	if not is_instance_valid(_page) or not ResourceLoader.exists(EXPLAIN):
		return ""
	var state: RefCounted = _page.get("state")
	var item: Dictionary = {}
	if _station.is_empty():
		item = state.item(int(_sim_item.uid))
	else: # 游戏默认会把它放到哪件装备上
		var place: Dictionary = load(PLACE).default_place(state, str(o.rune.key))
		item = state.item(int(place.get("uid", 0)))
		if item.is_empty():
			return "没有空位，进符文袋"
		o = {"rune": o.rune, "place": place}
	# 激活了什么在卡片上有，列表里只说激活
	return RegEx.create_from_string("(激活 \\d+ 件)：[^；]*").sub(load(EXPLAIN).text_of(state, item, o), "$1", true)


static func _row(p: float, title: String, text: String, real := "") -> String:
	var color := "#7ee06a" if p >= 0.3 else ("#5aa0ff" if p >= 0.1 else "#d8d4cc")
	return "[color=%s]%.1f%%[/color]  %s[color=#c4bcae]%s[/color]%s\n" % [color, p * 100.0,
		"[color=#ffffff]%s[/color]  " % _safe(title) if title != "" else "", _safe(text),
		"\n[color=#7ee0c0]%s[/color]" % _safe(real) if real != "" else ""]


static func _safe(text: String) -> String:
	return text.replace("\n", " ").replace("[", "[lb]")


func _set_text(text: String) -> void:
	var bar := _list.get_v_scroll_bar()
	var at := bar.value
	_list.text = text
	bar.set_deferred("value", at)


# ---------------- 尖塔装备 ----------------

func _refresh_spire() -> void:
	var entry: Dictionary = _page.gear()
	var tab := str(_page.get("tab"))
	var gear: Script = load("res://scripts/spire/spire_gear.gd")
	_panel.visible = tab in ["enhance", "reroll"] and not entry.is_empty() and not gear.is_wings(entry)
	if not _panel.visible:
		_key = 1
		return
	var key := hash([entry, tab, _page.vault.loadout])
	if key == _key:
		return
	_key = key
	var affixes: Script = load("res://scripts/spire/spire_affixes.gd")
	var held: Array = entry.get("lines", [])
	var note := "新词条概率"
	if tab == "enhance":
		var now := int(entry.get("enhance", 0))
		var next: Array = gear.LINE_LEVELS.filter(func(l): return l > now)
		if next.is_empty():
			_message("词条概率（{key} 隐藏）", "6 条已满，没有新词条")
			return
		_set_title("+%d 新增词条（{key} 隐藏）" % int(next[0]))
	else:
		held = held.filter(func(l): return l.get("locked", false))
		if held.size() == entry.get("lines", []).size():
			_message("词条概率（{key} 隐藏）", "没有可洗练的词条")
			return
		_set_title("洗练概率（{key} 隐藏）")
		note = "每条未锁词条的概率"
	var ids: Array = affixes.pool(gear.slot_of(entry), _page.vault.weapon_for(entry), held)
	var total := 0.0
	for id in ids:
		total += float(affixes.LINES[id].get("weight", 1.0))
	var span: Vector2 = load(D + "balance.gd").SPIRE_LINE_ROLL
	var mold: int = load("res://scripts/spire/spire_molds.gd").tier_of(entry)
	var grade := int(entry.get("grade", 0))
	var text := "[color=#a8a094]%s[/color]\n" % note
	for id in ids:
		var words := "随机一种武器元素"
		if id != affixes.ELEMENT:
			words = "%s  ~  %s" % [affixes.text({"id": id, "roll": span.x}, grade, mold), affixes.text({"id": id, "roll": span.y}, grade, mold)]
		text += _row(float(affixes.LINES[id].get("weight", 1.0)) / total, "", words)
	_set_text(text)
