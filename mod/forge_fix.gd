extends Node
## GEARSMITH 修正：+8“特性加强”把特性数值统一乘 1.6，但“每击杀 40 只敌人叠 1 层”的数值
## 是需要的击杀数，乘完变成 64，反而更慢。这里改成除以 1.6，也就是 25。
## 每次启动先用临时装备试跑游戏自己的加强：结果没有变差，就说明游戏已修好，本修正不再生效，
## 并把之前改过的倍率还原成游戏自己的值。

const EVO := "res://scripts/data/gear_evolution.gd"
const CATALOG := "res://scripts/data/item_catalog.gd"
const GAME_UI := "res://scripts/ui/game_ui.gd"
const TRAIT := "harvest_kill"
const EPIC := "boost_trait"

enum {UNKNOWN, BROKEN, FIXED, UNSUPPORTED}

static var status := UNKNOWN
static var good_scale := 1.0 ## 修正后的倍率
static var game_scale := 1.0 ## 游戏自己给的倍率

var _ui: Node = null
var _wait := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node.get_script() != null and node.get_script().resource_path == GAME_UI:
		_ui = node


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or not is_instance_valid(_ui):
		return
	_wait = 0.5
	var state: Variant = _ui.get("state")
	if not state is RefCounted or not state.get("items") is Array:
		return
	var changed := false
	for item in state.items:
		if item is Dictionary and correct(item):
			changed = true
	if not changed:
		return
	# 战斗中已经缓存了旧数值，让它重新汇总
	var trial: Variant = _ui.get("trial")
	if is_instance_valid(trial) and trial.get("gems") != null and trial.gems.get("traits") != null and trial.gems.traits.has_method("rebuild"):
		trial.gems.traits.rebuild(state)


## 有改动时返回 true。
static func correct(item: Dictionary) -> bool:
	var e: Variant = item.get("evo")
	if not e is Dictionary or str(e.get("trait", "")) != TRAIT or str(e.get("epic", "")) != EPIC:
		return false
	if status == UNKNOWN:
		probe()
	var now := float(e.get("trait_scale", 1.0))
	if status == BROKEN and is_equal_approx(now, game_scale):
		e.trait_scale = good_scale
		return true
	if status == FIXED and is_equal_approx(now, good_scale) and not is_equal_approx(good_scale, game_scale):
		e.trait_scale = game_scale
		return true
	return false


## 用临时装备走一遍游戏自己的流程，看“特性加强”现在是变好还是变差。
static func probe() -> void:
	status = UNSUPPORTED
	var evo: Script = load(EVO)
	var catalog: Script = load(CATALOG)
	if evo == null or catalog == null:
		return
	var has := {}
	for m in evo.get_script_method_list() + catalog.get_script_method_list():
		has[m.name] = true
	var traits: Variant = evo.get("TRAITS")
	var points: Variant = evo.get("KIND_POINTS")
	if not (has.has("apply") and has.has("trait_totals") and has.has("trait_text") and has.has("make")) \
			or not traits is Dictionary or not traits.has(TRAIT) or not points is Dictionary or not catalog.get("ITEMS") is Dictionary:
		return
	var key := ""
	for k in catalog.ITEMS:
		if str(catalog.ITEMS[k].slot) == "weapon":
			key = str(k)
			break
	var item: Dictionary = catalog.make(key, 1, 1)
	item.level = 8
	var e: Dictionary = item.get_or_add("evo", {"seed": 1, "done": []})
	e.done = [3, 5]
	e["trait"] = TRAIT
	e.trait_scale = 1.0
	var plain := float(evo.trait_totals([item]).get(TRAIT, 0.0))
	evo.apply(item, int(points.get("epic", 7)), {"evo": "epic", "id": EPIC})
	judge(evo, plain, float(evo.trait_totals([item]).get(TRAIT, 0.0)), float(item.evo.get("trait_scale", 1.0)))


static func judge(evo: Script, plain: float, boosted: float, scale: float) -> void:
	if plain < 2.0 or boosted <= 0.0 or scale <= 0.0:
		status = UNSUPPORTED # 数值含义变了，不碰
		return
	game_scale = scale
	good_scale = snappedf(1.0 / (float(evo.get("TRAIT_BOOST")) if evo.get("TRAIT_BOOST") != null else 1.6), 0.0001)
	# 汇总值变差，而且游戏显示的文字也是变差后的数，才认定还没修
	var says := str(evo.trait_text(TRAIT, scale)).contains(str(roundi(boosted)))
	status = BROKEN if boosted > plain and says else FIXED
