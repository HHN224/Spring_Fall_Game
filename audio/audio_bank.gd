extends RefCounted

## 音频槽 / Sound board
##
## 声音来自场景里的 AudioStreamPlayer 节点，**不再由代码合成**。
##
## 换音效：选中 Player/Audio/<Key>，把 .wav / .ogg 拖进它的 stream —— 没有
## 代码要改。没接文件就静默，不报错，方便先跑起来再补素材。
##
## 键名 = 子节点名的小写：Launch -> "launch"，Slam -> "slam"，以此类推。

const NAMES := ["launch", "slam", "land", "break", "complete"]

var game: Node2D
var players: Dictionary = {}
var warned: Dictionary = {}


func _init(owner_node: Node2D) -> void:
	game = owner_node


## 绑定一棵音频节点树（通常是 Player/Audio）。
func bind(root: Node) -> void:
	players.clear()
	for key in NAMES:
		players[key] = null
	if root == null:
		push_warning("no audio root bound: every sound will be silent")
		return
	for child in root.get_children():
		if child is AudioStreamPlayer:
			players[String(child.name).to_lower()] = child


func has(key: String) -> bool:
	return players.get(key) != null


## 静默版本：没有对应节点时只警告一次。
func play(key: String, strength: float) -> void:
	play_raw(key, strength)


func play_raw(key: String, strength: float) -> void:
	var node: AudioStreamPlayer = players.get(key)
	if node == null:
		if not warned.has(key):
			warned[key] = true
			push_warning("no audio node for '%s'" % key)
		return
	if node.stream == null:
		return  # 空槽：等素材补进来
	node.volume_db = linear_to_db(clampf(strength, 0.01, 1.0) * 0.54)
	node.play()
