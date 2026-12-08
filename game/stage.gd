extends RefCounted

## 搭舞台，并负责让它滚动。
##
## 层级：World 是唯一跟着相机移动的节点，所以它的子节点都可以直接写世界坐标。
##
##   Viewport (Control, 裁剪, 固定屏幕位置)
##   ├── Backfill   平底色，不滚动
##   └── World
##       ├── Backdrop  井道网格 / 平台 / 闸门 / 回收站
##       ├── <组件们>   每个组件自己画自己
##       ├── Fx        粒子与冲击环
##       └── Player    玩家场景（头/脚/弹簧/碰撞/音频/动画）

const ShaftBackdrop := preload("res://level/shaft_backdrop.gd")
const FxArt := preload("res://level/fx_art.gd")
const PlayerScene := preload("res://player/player.tscn")
const Palette := preload("res://ui/palette.gd")
const GridSpace := preload("res://visual/grid_space.gd")

var game: Node2D
var viewport: Control
var backfill: ColorRect
var world: Node2D
var backdrop: Node2D
var fx: Node2D
var player: Node2D


func _init(owner_node: Node2D) -> void:
	game = owner_node


func build(rooms: Array) -> void:
	_adopt_or_create()
	# 房间连同里面的平台/闸门/组件一起搬进世界节点：局部坐标不变，
	# 所以 body_rect() / grid_rect() 仍然是世界坐标。
	for room_node in rooms:
		room_node.reparent(world, false)
	if player == null:
		player = PlayerScene.instantiate()
		player.name = "Player"
		world.add_child(player)
	player.setup(game)


## 场景里已经摆好舞台节点就复用（`gamemod/game_mod.tscn`），没有才现建一套
## （`main.tscn` 这类只放 Coilfall + Level 的轻量场景）。两种用法结果完全一样。
func _adopt_or_create() -> void:
	viewport = game.get_node_or_null("Viewport") as Control
	if viewport == null:
		viewport = Control.new()
		viewport.name = "Viewport"
		viewport.position = Vector2(28, 104)
		viewport.size = game.VIEW_SIZE
		viewport.clip_contents = true
		viewport.mouse_filter = Control.MOUSE_FILTER_IGNORE
		game.add_child(viewport)

	backfill = viewport.get_node_or_null("Backfill") as ColorRect
	if backfill == null:
		backfill = ColorRect.new()
		backfill.name = "Backfill"
		backfill.color = Palette.INK
		backfill.size = viewport.size
		backfill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		viewport.add_child(backfill)
		viewport.move_child(backfill, 0)

	world = viewport.get_node_or_null("World") as Node2D
	if world == null:
		world = Node2D.new()
		world.name = "World"
		viewport.add_child(world)
	# 物理坐标以 World 为原点：地图实体可以挂在任意层级，碰撞矩形会把
	# Room / 分组节点的位移累加进来（见 visual/grid_space.gd）。
	GridSpace.mark_space(world)

	backdrop = world.get_node_or_null("Backdrop") as Node2D
	if backdrop == null:
		backdrop = ShaftBackdrop.new(game)
		world.add_child(backdrop)
	else:
		backdrop.set("game", game)

	fx = world.get_node_or_null("Fx") as Node2D
	if fx == null:
		fx = FxArt.new(game)
		world.add_child(fx)
	else:
		fx.set("game", game)

	player = world.get_node_or_null("Player") as Node2D
	# 场景树里的眼睛图标会写进 .tscn；一旦被关掉，游戏会整屏黑。
	# 这几个是画面必需的，这里强制打开并说明原因。
	_ensure_visible(viewport, "Viewport")
	_ensure_visible(backfill, "Backfill")
	_ensure_visible(world, "World")
	_ensure_visible(backdrop, "Backdrop")
	_ensure_visible(fx, "Fx")
	_ensure_visible(player, "Player")


func _ensure_visible(node: Node, label: String) -> void:
	var item := node as CanvasItem
	if item != null and not item.visible:
		push_warning("场景里的 %s 被隐藏了（场景树的眼睛图标），已自动打开" % label)
		item.visible = true


## 切到另一个房间时调用：把取景框换成那个房间配置的大小。
func set_view_size(size: Vector2i) -> void:
	if viewport == null:
		return
	var target := Vector2(size)
	if viewport.size == target:
		return
	viewport.size = target
	if backfill != null:
		backfill.size = target


## 滚动世界并刷新两个不属于组件的绘制层；玩家自己同步自己的子节点。
func tick() -> void:
	var tremor: Vector2 = Vector2(sin(game.shake * 7.0), cos(game.shake * 5.8)) * game.shake * 0.52
	world.position = -game.camera + tremor
	backdrop.queue_redraw()
	fx.queue_redraw()
	if player != null:
		player.sync()


## Player/Audio 这棵节点树，交给 audio_bank 绑定。
func audio_root() -> Node:
	if player == null:
		return null
	if player.get("audio_root") != null:
		return player.audio_root
	return player.find_child("Audio", true, false)
