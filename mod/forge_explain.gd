extends Node
## GEARSMITH 实际效果：给 +1 到 +10 的每个选项补一行“实际：……”。
## 做法是在局面副本上真的套用一次选项，再比较人物数值、流派件数和符文搭配。
## 只改显示，不改数值、存档和随机数。

const CHOICE := "res://scripts/ui/forge/forge_choice.gd"
const RELIC := "res://scripts/ui/forge/relic_card.gd"
const SHEET := "res://scripts/ui/pages/stats_sheet.gd"
const TOOLTIP := "res://scripts/ui/forge/item_tooltip.gd"
const STYLE := "res://scripts/ui/common/assembly_style.gd"
const D := "res://scripts/data/"
const MARK := "实际："
const ROLL := "倍率 "
const TINT := Color("7ee0c0")
const PLATE_MAX := 156.0 ## 描述区最高多少像素，再高会压到下面的重抽按钮
const FIX := "user://forge_safety/forge_fix.gd"
## 核对过的特性和词条（游戏 1.3.1）。以后新增的不在这里，会标明“未知”而不是乱猜
const KNOWN_TRAITS := "venom_cap venom_spread flame_time flame_bonus frost_time frost_threshold thunder_jump thunder_crit swift_rush swift_dash brutal_crit brutal_bleed soul_wisp soul_bite mark_burst mark_hit timing_burst timing_rest ward_guard ward_thorns earth_hazard earth_knock blood_rage blood_drink gravity_reach gravity_crush greed_gold greed_coin haste_skill haste_spell wither_sap wither_frail contraption_spike contraption_gear dash_cut dash_quick charge_power charge_speed fury_rage fury_guard clone_shadow clone_dodge assassin_strike assassin_low reaction_power reaction_gap harvest_kill harvest_power orbit_power orbit_spin barrage_power barrage_bounce blast_power blast_radius beam_power beam_glow curse_power curse_gold chrono_slow chrono_power strong_venom strong_flame strong_frost strong_thunder strong_swift strong_brutal strong_soul strong_mark strong_timing strong_ward strong_earth strong_blood strong_gravity strong_greed strong_haste strong_wither strong_contraption strong_dash strong_charge strong_fury strong_clone strong_assassin strong_reaction strong_harvest strong_orbit strong_barrage strong_blast strong_beam strong_curse strong_chrono wolf_more wolf_bite strong_wolf golem_scrap golem_tough strong_golem gale_push gale_crash strong_gale meteor_dust meteor_heavy strong_meteor hatch_quick hatch_fang strong_hatch drake_grow drake_burn strong_drake holy_often holy_smite strong_holy void_rift void_chance strong_void crow_more crow_peck strong_crow totem_more totem_aura strong_totem tide_wet tide_wave strong_tide echo_often echo_loud strong_echo relic_more relic_edge strong_relic mimic_eat mimic_bite strong_mimic undying_store undying_rise strong_undying pact_more pact_less strong_pact jotun_life jotun_bulk strong_jotun"
const KNOWN_AFFIXES := "damage_pct attack_speed_pct crit_chance crit_damage life move_speed element_level action_cooldown multiplier_double action_twice damage_taken_pct apex_fury apex_crit apex_swift apex_titan apex_element apex_echo apex_amplify apex_socket apex_reach apex_finisher apex_arts apex_tempo apex_phantom apex_vigor apex_volley apex_brawler reach_up finisher_up close_up far_up pierce_up skill_up skill_cd hold_up charge_fast hold_cd knock_up dash_cd life_share element_up revive weapon_element"
const KNOWN_EPICS := ["boost_trait", "boost_inscription", "double_crest", "boost_affixes", "rune_cooldown", "rune_element"]
## 依赖的游戏接口，对不上就停用说明，卡片保持原样
const API := {
	RELIC: ["card_w", "plate_need", "rune_plate", "_desc_height", "_measure_w", "_smooth_shrink"],
	SHEET: ["format"], TOOLTIP: ["rune_names"], STYLE: ["size_text", "wrap_text"],
	D + "gear_evolution.gd": ["apply", "catch_up", "offer_text", "trait_text", "trait_totals"],
	D + "item_catalog.gd": ["affix_spec", "affix_text", "affix_behavior", "apply_affix"],
	D + "gem_catalog.gd": ["describe", "mechanics", "missing", "needs", "provides_of", "spec", "worn_keys"],
	D + "crest_catalog.gd": ["short_name", "level_for", "tier_key"],
	D + "forge_mods.gd": ["is_mod", "totals"], D + "forge_build.gd": ["put_rune"],
	"res://scripts/core/game_state.gd": ["item", "shown_stats", "crest_counts", "branch_info", "equipped_item", "affix_total"]}
const API_CONSTS := {D + "gear_evolution.gd": ["TRAITS", "KIND_POINTS", "TRAIT_BOOST"], D + "item_catalog.gd": ["ITEMS"],
	D + "crest_catalog.gd": ["ORDER", "TIERS"], SHEET: ["NAMES"]}
const FAIL_MAX := 3 ## 连续出错几次后本次游戏内停用
const STATS := ["dps", "damage", "attack_speed", "crit_chance", "crit_damage", "life", "damage_taken", "resist",
	"move_speed", "dash_cooldown", "reach", "projectile_speed", "skill_recharge", "rune_cooldown"]
## 数值代表“需要多少次”，越小越好，加强后反而变差
const LOWER_IS_BETTER := ["harvest_kill"]
## 战斗里按整数取用的特性
const WHOLE := {"barrage_bounce": "int", "crow_more": "int", "relic_more": "int", "totem_more": "int",
	"thunder_jump": "round", "frost_threshold": "round"}
## 特性要靠什么才能触发（任意一个即可）；没列出的特性单独就能生效
const TRAIT_NEEDS := {
	"venom": ["poison"], "flame": ["burn"], "frost": ["freeze"], "thunder_jump": ["shock"], "thunder_crit": ["shock"],
	"soul_bite": ["spirit"], "mark_burst": ["mark"], "strong_mark": ["mark"], "ward_thorns": ["shield"],
	"earth_hazard": ["ground"], "strong_earth": ["ground"], "gravity_reach": ["pull", "field"], "gravity_crush": ["pull"],
	"strong_gravity": ["pull", "field"], "haste_spell": ["action"], "wither_frail": ["weak"],
	"contraption_gear": ["trap", "turret", "spirit"], "clone_shadow": ["shadow"], "reaction": ["react"],
	"harvest_power": ["harvest"], "strong_harvest": ["harvest"], "orbit": ["orbiter"], "barrage": ["shot_volley"],
	"blast": ["bombing"], "beam": ["ray", "beam_heat"], "curse": ["cursed"], "chrono": ["timeslow"], "wolf": ["wolf"],
	"golem": ["golem"], "gale": ["blown", "twister"], "meteor": ["stardust"], "hatch": ["egg"], "drake": ["drake"],
	"holy": ["pillar"], "void": ["rift"], "totem": ["totem"], "tide_wet": ["wet"], "tide": ["tidal", "whirlpool"],
	"echo": ["echo"], "mimic": ["mimic"], "relic": ["relic"], "undying": ["spare_life"], "pact": ["pact"],
	"jotun_bulk": ["bulk"], "strong_jotun": ["bulk"]}
const TAG_NAMES := {"action": "动作符文", "elem": "武器元素", "capspd": "2 颗攻速符文或 4 件迅捷", "react": "2 种不同元素"}
const MOD_NAMES := {"reach_pct": "攻击距离", "projectile_speed_pct": "弹速", "knock_pct": "击退", "finisher_pct": "终结技伤害",
	"close_pct": "贴身伤害", "far_pct": "远射伤害", "skill_pct": "技能伤害", "hold_pct": "长按招式伤害",
	"charge_time_pct": "蓄力时间", "plain_hit_pct": "未暴击伤害", "hold_cooldown_pct": "长按招式冷却", "skill_recharge_pct": "技能充能时间",
	"element_pct": "元素伤害"}
const ELEMENT_TAGS := {"fire": "burn", "frost": "freeze", "poison": "poison", "thunder": "shock", "bleed": "bleed"}
const RUNE_TYPES := {"action_cooldown": "action", "action_twice": "action", "apex_echo": "action",
	"multiplier_double": "multiplier", "apex_amplify": "multiplier"}

static var _checked := false
static var _usable := false
static var _fails := 0
static var _cache := {}
static var _cache_key := 0
static var _sim: RefCounted = null
static var _tag_crest := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)


# ---------------- 卡片 ----------------

## 卡片进场时整排的高度还没定，趁这时加上说明，后面的排版由游戏自己完成。
func _on_node_added(node: Node) -> void:
	if not node is Control:
		return
	var choice := node.get_parent()
	if choice == null or choice.get_script() == null or choice.get_script().resource_path != CHOICE:
		return
	if not node.get("offer") is Dictionary or not node.has_method("needed_height") or not choice.get("target") is Dictionary or choice.target.is_empty():
		return
	if not TranslationServer.get_locale().begins_with("zh") or not usable():
		return
	if not (node.has_method("_make_relic") and node.has_method("_make_rune_relic") and "relic" in node and "over" in node and "lines" in node):
		return
	if node.relic != null:
		_grow_relic(choice, node)
	else:
		var said := _fresh(choice, node.offer)
		if not said.is_empty():
			var style: Script = load(STYLE)
			node.lines.append_array(style.wrap_text(_join(said), node.size.x - 32.0, 12))


func _grow_relic(choice: Control, card: Control) -> void:
	var relic: Script = load(RELIC)
	var width: float = relic.card_w() - 40.0
	var plate := 0.0
	for o in choice.offers:
		var base := _plate_of(choice, relic, o)
		plate = maxf(plate, base + _height(relic, _fit(relic, _fresh(choice, o), width, PLATE_MAX - base), width))
	plate = minf(ceilf(plate / 2.0) * 2.0, maxf(PLATE_MAX, card.relic._plate_h))
	var own := _plate_of(choice, relic, card.offer)
	var text := _fit(relic, _fresh(choice, card.offer), width, plate - own)
	if text == "" and plate <= card.relic._plate_h:
		return
	var old: Array = [card.relic, card.over]
	var old_size := card.size
	for node in old:
		card.remove_child(node)
	relic.plate_floor = plate
	if card.offer.has("evo"):
		card._make_relic()
	else:
		card._make_rune_relic()
	relic.plate_floor = 0.0
	if not is_instance_valid(card.relic) or card.relic == old[0] or card.over == old[1] or card.relic.get_parent() != card:
		# 新卡面没建成，放回原来的
		for node in card.get_children():
			card.remove_child(node)
			node.queue_free()
		card.relic = old[0]
		card.over = old[1]
		for node in old:
			card.add_child(node)
		card.size = old_size
		_fail()
		return
	for node in old:
		node.free()
	if text == "":
		return
	var desc: RichTextLabel = card.relic.get_node_or_null("Description")
	if desc == null:
		return
	var high := _height(relic, text, width)
	var bottom := desc.position.y + desc.size.y
	desc.size.y = minf(desc.size.y - high, own)
	var style: Script = load(STYLE)
	var body := desc.get_parsed_text()
	if relic._desc_height(body, style.FONT, 12, relic._measure_w(width)) > desc.size.y: # 地方变小了，换成小字
		desc.add_theme_font_override("normal_font", style.SMALL_FONT)
		style.size_text(desc, 10, "normal_font_size")
		desc.add_theme_constant_override("line_separation", 0)
		card.relic._smooth_shrink(desc, body)
	var line := RichTextLabel.new()
	line.name = "RealEffect"
	line.bbcode_enabled = true
	line.scroll_active = false
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_font_override("normal_font", style.SMALL_FONT)
	style.size_text(line, 10, "normal_font_size")
	line.add_theme_constant_override("line_separation", 0)
	line.add_theme_color_override("default_color", TINT)
	line.text = "[center]%s[/center]" % text.replace("[", "[lb]")
	line.position = Vector2(desc.position.x, bottom - high)
	line.size = Vector2(desc.size.x, high)
	card.relic.add_child(line)


## 卡片底部自带“现在→选后”的数值行，那里已经写了的不再重复。
static func _fresh(choice: Control, offer: Dictionary) -> PackedStringArray:
	var said := explain(choice.state, choice.target, offer)
	if said.is_empty():
		return said
	if choice.has_method("preview"):
		var shown: Variant = choice.preview(choice.state, choice.target, offer)
		if shown is Array:
			said = without(said, shown)
	var roll := roll_text(choice.target, offer)
	if roll != "":
		said = PackedStringArray([roll]) + said
	return said


## 刻印的数值是基准乘以随机倍率再取整，这里按取整后的数值倒推倍率。
static func roll_text(item: Dictionary, offer: Dictionary) -> String:
	if str(offer.get("evo", "")) != "inscription" or not offer.get("lines") is Array:
		return ""
	var evo: Script = load(D + "gear_evolution.gd")
	var ic: Script = load(D + "item_catalog.gd")
	var limit: Variant = evo.get("ROLL_RANGE")
	var share: Variant = evo.get("MIX_SHARE") if offer.has("mix") else 1.0
	if not limit is Vector2 or not share is float or not evo.get("INSCRIPTIONS") is Dictionary:
		return ""
	var part := "weapon" if str(ic.ITEMS[item.key].slot) == "weapon" else "armour"
	var bases: Array = []
	for id in [str(offer.id), str(offer.get("mix", ""))]:
		bases.append_array(evo.INSCRIPTIONS.get(id, {}).get(part, []))
	if bases.is_empty() or bases.size() != offer.lines.size():
		return ""
	var out := PackedStringArray()
	for i in bases.size():
		var base := absf(float(bases[i][1])) * float(share)
		if str(bases[i][0]) != str(offer.lines[i][0]) or base <= 0.0:
			return ""
		var step := float(ic.affix_spec(str(bases[i][0])).get("step", 1))
		out.append("×%.2f（%s~%s）" % [absf(float(offer.lines[i][1])) / base,
			_num(maxf(step, snappedf(base * limit.x, step))), _num(maxf(step, snappedf(base * limit.y, step)))])
	return ROLL + "\n".join(out)


## 倍率单独占一行，其余的接在“实际：”后面。
static func _join(said: PackedStringArray) -> String:
	if said.is_empty():
		return ""
	if not said[0].begins_with(ROLL):
		return MARK + "；".join(said)
	return said[0] + ("\n" + MARK + "；".join(said.slice(1)) if said.size() > 1 else "")


static func without(said: PackedStringArray, shown: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for text in said:
		var keep := text
		for row in shown:
			if not row is Dictionary:
				continue
			var stat := str(row.get("stat", ""))
			if stat == "crest":
				var short := str(load(D + "crest_catalog.gd").short_name(str(row.get("crest", ""))))
				var head := "%s %s→%s，" % [short, row.get("now"), row.get("next")]
				if text.begins_with(head): # 件数已经有了，只留差几件或激活了什么
					keep = short + text.trim_prefix(head)
			elif text.contains("→") and text.begins_with("符文孔 " if stat == "sockets" else str(row.get("name", "")) + " "):
				keep = ""
		if keep != "":
			out.append(keep)
	return out


static func _plate_of(choice: Control, relic: Script, o: Dictionary) -> float:
	if o.get("rune") is Dictionary:
		return relic.rune_plate(o.rune)
	return relic.plate_need(load(D + "gear_evolution.gd").offer_text(choice.target, o), 40.0)


static func _height(relic: Script, text: String, width: float) -> float:
	if text == "":
		return 0.0
	var high := 0.0
	for line in text.split("\n"):
		high += ceilf(relic._desc_height(line, load(STYLE).SMALL_FONT, 10, relic._measure_w(width)))
	return high + 4.0


## 放不下时从最不重要的一条开始省略，面板里仍有完整说明。
static func _fit(relic: Script, said: PackedStringArray, width: float, room: float) -> String:
	var keep := said.duplicate()
	while keep.size() > 1 and _height(relic, _join(keep), width) > room:
		keep.remove_at(keep.size() - 1)
	return _join(keep)


# ---------------- 接口自检 ----------------

static func usable() -> bool:
	if not _checked:
		_checked = true
		var lost := missing_api(API, API_CONSTS)
		_usable = lost.is_empty()
		if not _usable:
			print("forge_explain: 游戏接口有变化，实际效果已停用：", ", ".join(lost))
	return _usable and _fails < FAIL_MAX


static func missing_api(api: Dictionary, consts: Dictionary) -> PackedStringArray:
	var lost := PackedStringArray()
	for path in api:
		var script: Script = load(path) if ResourceLoader.exists(path) else null
		if script == null:
			lost.append(path)
			continue
		var has := {}
		for m in script.get_script_method_list():
			has[str(m.name)] = true
		for name in api[path]:
			if not has.has(name):
				lost.append(path.get_file() + ":" + name)
	for path in consts:
		var script: Script = load(path) if ResourceLoader.exists(path) else null
		for name in consts[path]:
			if script == null or script.get(name) == null: # 常量和静态变量都能这样取
				lost.append(path.get_file() + ":" + name)
	return lost


static func _fail() -> void:
	_fails += 1
	_sim = null
	if _fails >= FAIL_MAX:
		print("forge_explain: 连续出错，实际效果已停用")


# ---------------- 说明 ----------------

static func text_of(state: RefCounted, item: Dictionary, offer: Dictionary) -> String:
	return "；".join(explain(state, item, offer))


## 返回这个选项的实际效果，按重要程度排列。
static func explain(state: RefCounted, item: Dictionary, offer: Dictionary) -> PackedStringArray:
	if state == null or item.is_empty() or offer.is_empty() or not TranslationServer.get_locale().begins_with("zh") or not usable():
		return PackedStringArray()
	var worn: Array = state.equipped.values().map(func(uid): return state.item(int(uid)))
	var key := hash([state.get_instance_id(), item, worn, state.harvest, state.crest_bonus, state.character, state.gold])
	if key != _cache_key or _sim == null:
		_cache_key = key
		_cache = {}
		_sim = load("user://forge_safety/forge_odds.gd").clone_state(state)
		_sim.pending_choice = {}
	var id := hash(offer)
	if not _cache.has(id):
		_cache[id] = PackedStringArray()
		var said := _work_out(_sim, int(item.uid), offer)
		if said.is_empty(): # 正常情况至少有一条，空的说明中途出错
			_fail()
			return said
		_cache[id] = said
	return _cache[id]


static func _work_out(s: RefCounted, uid: int, offer: Dictionary) -> PackedStringArray:
	var ic: Script = load(D + "item_catalog.gd")
	var evo: Script = load(D + "gear_evolution.gd")
	var gc: Script = load(D + "gem_catalog.gd")
	var item: Dictionary = s.item(uid)
	if item.is_empty():
		return PackedStringArray()
	var slot := str(ic.ITEMS[item.key].slot)
	var had: Variant = s.equipped.get(slot)
	s.equipped[slot] = uid # 背包里的装备按“穿上后”计算
	var held := item.duplicate(true)
	var kind := str(offer.get("evo", ""))
	if kind in ["trait", "epic"]:
		evo.catch_up(item, int(evo.KIND_POINTS[kind])) # 缺的前置刻印、特质先补齐，不算进这次的变化
	var base := item.duplicate(true)
	var before := _snapshot(s)
	var rune: Dictionary = offer.rune if offer.get("rune") is Dictionary else {}
	var place: Dictionary = offer.get("place", {})
	var row := "engraved" if not rune.is_empty() and gc.is_engraving(str(rune.key)) else "sockets"
	var swap: bool = not place.is_empty() and int(place.get("index", -1)) >= 0 and int(place.index) < item.get(row, []).size()
	if swap: # 奖励里的符文按游戏默认的位置放，孔满时会换掉旧的
		item[row][int(place.index)] = rune.duplicate(true)
	elif not rune.is_empty():
		load(D + "forge_build.gd").put_rune(item, str(rune.key), int(rune.get("level", 1)))
	elif kind == "move":
		pass
	elif kind != "":
		evo.apply(item, int(evo.KIND_POINTS.get(kind, 0)), offer)
		if ResourceLoader.exists(FIX):
			load(FIX).correct(item)
	elif offer.has("crest"):
		item.crests.append(offer.crest)
	elif offer.has("id"):
		ic.apply_affix(item, {"id": offer.id, "value": offer.value})
	var after := _snapshot(s)
	var have: Dictionary = gc.mechanics(s)
	for worn in s.equipped.values():
		for affix in s.item(int(worn)).get("affixes", []):
			if str(affix.id) == "weapon_element": # +9 的武器元素也能提供搭配
				have[ELEMENT_TAGS.get(ic.WEAPON_ELEMENTS[clampi(int(affix.value) - 1, 0, 4)], "")] = true
				have["elem"] = true
	var out := PackedStringArray()
	if not rune.is_empty():
		_say_same_rune(out, gc, base, item, rune)
		if swap and not place.get("old", {}).is_empty():
			out.append("换掉" + str(TranslationServer.translate(gc.name_key(str(place.old.key)))))
		if out.is_empty() or not out[0].begins_with("已有同名"):
			_say_rune(out, gc, item, rune, have, float(after.stats.damage), float(after.stats.life))
	elif kind == "trait" or (kind == "epic" and evo.TRAITS.has(str(offer.id))):
		_say_trait(out, s, evo, str(offer.id), have, after)
	elif kind == "epic":
		_say_epic(out, evo, base, item, s, str(offer.id))
	elif offer.has("id"):
		_say_affix(out, ic, item, s, str(offer.id), before, after)
	_say_crests(out, s, before.crests, after.crests)
	_say_stats(out, before.stats, after.stats)
	if kind == "" and rune.is_empty() and item.sockets.size() != base.sockets.size():
		out.append("符文孔 %d→%d" % [base.sockets.size(), item.sockets.size()])
	item.clear()
	item.merge(held)
	if had == null:
		s.equipped.erase(slot)
	else:
		s.equipped[slot] = had
	if out.is_empty():
		var known := fm_known(offer) if kind == "" and rune.is_empty() else true
		out.append("无需搭配" if known else "新词条，搭配未知")
	return out


static func fm_known(offer: Dictionary) -> bool:
	var id := str(offer.get("id", ""))
	return id in KNOWN_AFFIXES.split(" ") or load(D + "forge_mods.gd").is_mod(id)


static func _snapshot(s: RefCounted) -> Dictionary:
	return {"stats": s.shown_stats(), "crests": s.crest_counts(), "mods": load(D + "forge_mods.gd").totals(s)}


static func _num(value: float) -> String:
	return str(int(roundf(value))) if is_equal_approx(value, roundf(value)) else str(snappedf(value, 0.01))


static func _say_stats(out: PackedStringArray, a: Dictionary, b: Dictionary) -> void:
	var sheet: Script = load(SHEET)
	for stat in STATS:
		if not a.has(stat) or not b.has(stat):
			continue
		var was: String = sheet.format(stat, float(a[stat]))
		var now: String = sheet.format(stat, float(b[stat]))
		if stat == "attack_speed":
			was = "%.2f" % float(a[stat])
			now = "%.2f" % float(b[stat])
		if was != now:
			out.append("%s %s→%s" % [TranslationServer.translate(sheet.NAMES[stat]), was, now])


static func _say_crests(out: PackedStringArray, s: RefCounted, a: Dictionary, b: Dictionary) -> void:
	var cc: Script = load(D + "crest_catalog.gd")
	for crest in cc.ORDER:
		var was := int(a.get(crest, 0))
		var now := int(b.get(crest, 0))
		if was == now:
			continue
		var head := "%s %d→%d" % [cc.short_name(crest), was, now]
		var tier: int = cc.level_for(now)
		var next: Array = cc.TIERS.filter(func(t): return t > now)
		if tier > cc.level_for(was):
			var branch := str(s.branch_info().get(crest, {}).get("active", ""))
			var words := str(TranslationServer.translate(cc.tier_key(crest, tier, branch)))
			out.append("%s，激活 %d 件：%s" % [head, tier, words.get_slice("。", 0).replace("；", "，")])
		elif next.is_empty():
			out.append(head + "，已满档")
		else:
			out.append("%s，差 %d 件激活" % [head, int(next[0]) - now])


## 搭配标签没有现成的中文名，用提供它的符文最常见的流派来称呼。
static func _tag_name(tag: String) -> String:
	if TAG_NAMES.has(tag):
		return TAG_NAMES[tag]
	if _tag_crest.is_empty():
		var gc: Script = load(D + "gem_catalog.gd")
		var votes := {}
		for key in gc.GEMS:
			for t in gc.provides_of(key):
				for crest in gc.spec(key).get("crests", []):
					var row: Dictionary = votes.get_or_add(t, {})
					row[crest] = int(row.get(crest, 0)) + 1
		for t in votes:
			var most: int = votes[t].values().max()
			_tag_crest[t] = votes[t].keys().filter(func(c): return votes[t][c] == most)
	var found: Array = _tag_crest.get(tag, []).map(func(c): return load(D + "crest_catalog.gd").short_name(c))
	return "或".join(found.slice(0, 2)) + "符文" if not found.is_empty() else "对应符文"


static func _names(tags: Array) -> String:
	var seen := PackedStringArray()
	for t in tags:
		var n := _tag_name(str(t))
		if not n in seen:
			seen.append(n)
	return "、".join(seen)


static func _points(out: PackedStringArray, text: String, damage: float, life: float) -> void:
	for pair in [["([\\d.]+)% 武器伤害", damage, "%s%≈%d 伤害"], ["最大生命的 ([\\d.]+)%", life, "%s%≈%d 生命"],
			["([\\d.]+)% 最大生命", life, "%s%≈%d 生命"]]:
		for m in RegEx.create_from_string(pair[0]).search_all(text):
			var said: String = pair[2].replace("%s", m.get_string(1)).replace("%d", str(maxi(1, roundi(float(m.get_string(1)) * pair[1] / 100.0))))
			if not said in out:
				out.append(said)


## 同一件装备上的同名符文只取较高等级，不会叠加。
static func _say_same_rune(out: PackedStringArray, gc: Script, old: Dictionary, item: Dictionary, rune: Dictionary) -> void:
	var find := func(from: Dictionary) -> int:
		for entry in from.get("sockets", []) + from.get("engraved", []):
			if str(entry.get("key", "")) == str(rune.key):
				return int(entry.get("level", 1))
		return 0
	var was: int = find.call(old)
	var now: int = find.call(item)
	if was > 0 and was == now:
		out.append("已有同名，选了无效")
	elif was > 0:
		out.append("已有同名 %d→%d 级" % [was, now])


static func _say_rune(out: PackedStringArray, gc: Script, item: Dictionary, rune: Dictionary, have: Dictionary, damage: float, life: float) -> void:
	var key := str(rune.key)
	var text: String = gc.describe(key, int(rune.get("level", 1)))
	var lacking: Array = gc.missing(key, have)
	if not lacking.is_empty():
		out.append("缺%s，暂无效" % _names(lacking))
	elif "action" in gc.needs(key) and text.contains("这件装备"):
		var names: String = load(TOOLTIP).rune_names(item, "action")
		out.append("作用于%s" % names if names != "" else "缺动作符文，暂无效")
	elif gc.needs(key).any(func(t): return not t in gc.provides_of(key)):
		out.append("搭配已齐")
	_points(out, text, damage, life)


static func _trait_needs(evo: Script, id: String) -> Array:
	if id.begins_with("tide") or id == "strong_tide":
		return TRAIT_NEEDS.tide_wet if id == "tide_wet" else TRAIT_NEEDS.tide
	return TRAIT_NEEDS.get(id, TRAIT_NEEDS.get(str(evo.TRAITS[id].crest), []))


static func _say_trait(out: PackedStringArray, s: RefCounted, evo: Script, id: String, have: Dictionary, after: Dictionary) -> void:
	var need := _trait_needs(evo, id)
	if not id in KNOWN_TRAITS.split(" "):
		out.append("新特性，搭配未知")
	elif id == "timing_rest":
		var gc: Script = load(D + "gem_catalog.gd")
		if not gc.worn_keys(s).any(func(k): return gc.spec(str(k)).get("type", "") == "timing"):
			out.append("缺时机符文，暂无效")
	elif id in ["harvest_power", "strong_harvest"]:
		var cap := int(load(D + "balance.gd").CRESTS.harvest.layer_cap)
		var per: float = evo.TRAITS[id].value
		var now := mini(int(s.harvest), cap)
		out.append("现 %d 层 +%s%%，满 %d 层 +%s%%" % [now, _num(per * now), cap, _num(per * cap)])
	elif not need.is_empty() and not need.any(func(t): return have.has(t)):
		var own: String = load(D + "crest_catalog.gd").short_name(str(evo.TRAITS[id].crest))
		out.append("缺%s，暂无效" % (TAG_NAMES[need[0]] if TAG_NAMES.has(need[0]) else own + "符文"))
	elif not need.is_empty():
		out.append("搭配已齐")
	_points(out, evo.trait_text(id, 1.0), float(after.stats.damage), float(after.stats.life))


static func _say_epic(out: PackedStringArray, evo: Script, old: Dictionary, item: Dictionary, s: RefCounted, id: String) -> void:
	var ic: Script = load(D + "item_catalog.gd")
	if not id in KNOWN_EPICS:
		out.append("新效果，以描述为准")
		return
	match id:
		"boost_trait":
			var own := str(old.evo.get("trait", ""))
			var size := float(evo.TRAITS[own].value)
			var text := "%s %s→%s" % [evo.offer_title({"evo": "trait", "id": own}), _num(snappedf(size, 0.1)), _num(snappedf(size * float(item.evo.get("trait_scale", 1.0)), 0.1))]
			if own in LOWER_IS_BETTER:
				var a := float(evo.trait_totals([old]).get(own, 0.0))
				var b := float(evo.trait_totals([item]).get(own, 0.0))
				text += "，更快" if b < a else ("，反而变弱" if b > a else "，不变")
			elif WHOLE.has(own):
				var worn: Array = s.equipped.keys().map(func(slot): return s.equipped_item(slot))
				var total: float = evo.trait_totals(worn).get(own, 0.0)
				var less: float = total - float(evo.TRAITS[own].value) * (evo.TRAIT_BOOST - 1.0)
				var a := int(less + 0.001) if WHOLE[own] == "int" else roundi(less)
				var b := int(total + 0.001) if WHOLE[own] == "int" else roundi(total)
				text += "，取整后" + ("没提升" if a == b else " %d→%d" % [a, b])
			out.append(text)
		"boost_inscription", "boost_affixes":
			var changed := 0
			for i in old.affixes.size():
				if not is_equal_approx(float(old.affixes[i].value), float(item.affixes[i].value)):
					changed += 1
					out.append("%s → %s" % [ic.affix_text(old.affixes[i]), ic.affix_text(item.affixes[i])])
			if changed == 0:
				out.append("没有可加强的，无效")
			elif id == "boost_affixes" and changed < old.affixes.size():
				out.append("另 %d 条不变" % (old.affixes.size() - changed))
		"rune_cooldown", "rune_element":
			_say_runes(out, item, "action")


static func _say_runes(out: PackedStringArray, item: Dictionary, type: String) -> void:
	var names: String = load(TOOLTIP).rune_names(item, type)
	var what := "动作符文" if type == "action" else "倍率符文"
	out.append("作用于" + names if names != "" else "缺%s，暂无效" % what)


static func _say_affix(out: PackedStringArray, ic: Script, item: Dictionary, s: RefCounted, id: String, before: Dictionary, after: Dictionary) -> void:
	var fm: Script = load(D + "forge_mods.gd")
	var type := str(RUNE_TYPES.get(ic.affix_behavior(id), ""))
	if type != "":
		_say_runes(out, item, type)
	if fm.is_mod(id):
		for k in after.mods:
			var a := float(before.mods.get(k, 0.0))
			var b := float(after.mods[k])
			if MOD_NAMES.has(k) and not is_equal_approx(a, b):
				out.append("%s %+d%%→%+d%%" % [MOD_NAMES[k], roundi(a), roundi(b)])
		return
	var spec: Dictionary = ic.affix_spec(id)
	if str(spec.get("tier", "")) != "basic":
		return
	var total: float = s.affix_total(id)
	var mine := 0.0
	for affix in item.affixes:
		if str(affix.id) == id:
			mine = float(affix.value) # 刚加上的在最后
	if total > mine + 0.001:
		out.append("合计 " + str(ic.affix_text({"id": id, "value": total})))
