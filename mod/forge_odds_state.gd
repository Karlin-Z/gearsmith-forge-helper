extends "res://scripts/core/game_state.gd"
## 只供词条概率模拟使用的状态副本：模拟期间符文池不变，缓存它以免每次重新过滤上千个符文。

var _sim_pools := {}


func rune_pool() -> Array:
	if _pool_once != null:
		return super()
	if not _sim_pools.has(forge_slot):
		_sim_pools[forge_slot] = super()
	return _sim_pools[forge_slot].duplicate()
