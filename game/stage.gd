extends RefCounted

## 搭舞台：世界渲染进一个 SubViewport，再显示到被裁剪的 Viewport 区域里。
##
## 镜头是**真正的 Camera2D 节点**（挂在 World 下面），不是手动平移世界：
##
##   Viewport (Control, 裁剪, 固定屏幕位置)
##   ├── Backfill          平底色（在 SubViewport 后面）
##   └── WorldView (SubViewportContainer)
##       └── WorldViewport (SubViewport, 透明底)
##           └── World (Node2D, 物理坐标原点)
##               ├── Camera     (Camera2D)  ← 镜头，由 game/room_camera.gd 驱动
##               ├── Backdrop   井道网格 / 房间名
##               ├── <房间们>    平台 / 闸门 / 回收站 / 组件
##               ├── Fx         粒子与冲击环
##               └── Player     玩家
##
## 为什么要 SubViewport：界面（HUD）直接画在窗口上，世界要裁到固定区域里，
## 而 Camera2D 只能影响整个 canvas。用 SubViewport 把世界单独渲染成一张图，
## 再贴进被裁剪的 Control 区域，Camera2D 就只影响世界、不影响界面。

const ShaftBackdrop := preload("res://level/shaft_backdrop.gd")
const FxArt := preload("res://level/fx_art.gd")
const PlayerScene := preload("res://player/player.tscn")
const Palette := preload("res://ui/palette.gd")
const GridSpace := preload("res://visual/grid_space.gd")
const ShaftBuilder := preload("res://game/shaft_builder.gd")

var game: Node2D
var viewport: Control
var backfill: ColorRect
var world_view: SubViewportContainer
var sub_viewport: SubViewport
var world: Node2D
var camera2d: Camera2D
var backdrop: Node2D
var fx: Node2D
var player: Node2D
## 本帧镜头覆盖的世界矩形，由 room_camera 通过 set_camera_view() 设置。
var _camera_rect := Rect2()
## 一切能被剔除出取景框的外观槽：关卡几何（平台/闸门/回收站/井壁）和组件。
## 剔除**只隐藏 CanvasItem**：机关照常 tick，求解器读的是数据矩形，
## 与节点可见性无关。主井只看得到一间房，试验场有十三站——美术细节回来
## 之后不剔除就会全部每帧绘制（实测会把试验场拖到 ~24 fps）。
var cull: Array[Dictionary] = []


func _init(owner_node: Node2D) -> void:
	game = owner_node


func build(level: Node2D) -> void:
	_adopt_or_create()
	# 房间连同里面的平台/闸门/组件一起搬进世界节点：局部坐标不变，
	# 所以 body_rect() / grid_rect() 仍然是世界坐标。
	# Level 的**全部子分支**都要搬（不只房间）：像主井的 Walls、拼接关卡的
	# 跨房间桥这类直接挂在 Level 下的几何体，如果留在 World 外面，它们画在
	# 主窗口画布上而不是裁剪的 SubViewport 里——碰撞靠 GridSpace 凑巧对得上，
	# 外观却完全不在取景框内（井壁因此整个消失）。
	var branches := level.get_children()
	for branch in branches:
		branch.reparent(world, false)
	_build_cull(branches)
	# 分支追加会排在 Fx 之后（房间盖住粒子）；Fx 应该在世界之上、玩家之下。
	if fx != null and fx.get_parent() == world:
		world.move_child(fx, world.get_child_count() - 1 if player == null else player.get_index())
	if player == null:
		player = PlayerScene.instantiate()
		player.name = "Player"
		world.add_child(player)
	player.setup(game)


## 收集可剔除的外观槽。闸门按扫描器同样的 flatten 顺序编号——这个序号就是
## game.gates / terrain 表里的 gate 下标，碎闸板计数 `game.broken` 靠它对齐。
## `branches` 是搬移前缓存的 Level 子分支列表（搬移后 Level 已空）。
func _build_cull(branches: Array) -> void:
	cull.clear()
	var gate_index := 0
	for branch in branches:
		for node in ShaftBuilder.flatten(branch):
			var art := node.get_node_or_null("Visual") as CanvasItem
			if art == null:
				continue
			var is_gate: bool = node.has_method("is_gate")
			cull.append({"node": node, "art": art,
				"gate": gate_index if is_gate else -1,
				"dock": node.has_method("is_dock")})
			if is_gate:
				gate_index += 1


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

	# 世界的容器：SubViewportContainer 把 SubViewport 的图贴进 Viewport 区域。
	world_view = viewport.get_node_or_null("WorldView") as SubViewportContainer
	if world_view == null:
		world_view = SubViewportContainer.new()
		world_view.name = "WorldView"
		world_view.stretch = true
		world_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		world_view.size = viewport.size
		viewport.add_child(world_view)

	sub_viewport = world_view.get_node_or_null("WorldViewport") as SubViewport
	if sub_viewport == null:
		sub_viewport = SubViewport.new()
		sub_viewport.name = "WorldViewport"
		sub_viewport.transparent_bg = true
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sub_viewport.disable_3d = true
		sub_viewport.handle_input_locally = false
		world_view.add_child(sub_viewport)

	# 场景里如果已经摆了一个 World（作者手写的 gamemod 场景），搬进 SubViewport；
	# 否则新建一个。
	var authored := viewport.get_node_or_null("World") as Node2D
	if authored != null:
		authored.reparent(sub_viewport, false)
	world = sub_viewport.get_node_or_null("World") as Node2D
	if world == null:
		world = Node2D.new()
		world.name = "World"
		sub_viewport.add_child(world)
	# 物理坐标以 World 为原点：地图实体可以挂在任意层级，碰撞矩形会把
	# Room / 分组节点的位移累加进来（见 visual/grid_space.gd）。
	GridSpace.mark_space(world)

	# 镜头：优先用场景里摆好的 Camera2D（gamemod 场景里能看到它），没有才建。
	camera2d = world.get_node_or_null("Camera") as Camera2D
	if camera2d == null:
		camera2d = Camera2D.new()
		camera2d.name = "Camera"
		world.add_child(camera2d)
	camera2d.enabled = true
	camera2d.anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
	camera2d.position_smoothing_enabled = false
	camera2d.zoom = Vector2.ONE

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
	_ensure_visible(world_view, "WorldView")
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
	set_camera_view(Vector2(size), Rect2(game.camera, Vector2(size)))


## 应用一帧的取景：`screen` 是画面区域（UI 像素），`world` 是它覆盖的世界矩形。
##
## 缩放交给 Camera2D.zoom（SubViewportContainer 开了 stretch，会把 SubViewport
## 尺寸强制成容器尺寸，所以不能靠改 SubViewport 尺寸来缩放）。
## world 比 screen 大 = 缩小画面看更多世界。
func set_camera_view(screen: Vector2, world: Rect2) -> void:
	if world.size.x <= 0.0 or world.size.y <= 0.0:
		return
	_camera_rect = world
	if viewport != null and not viewport.size.is_equal_approx(screen):
		viewport.size = screen
		if backfill != null:
			backfill.size = screen
		if world_view != null:
			world_view.size = screen


## 刷新镜头和两个不属于组件的绘制层；玩家自己同步自己的子节点。
## 同一帧里还负责：离屏剔除 + 闸门/回收站的全局状态反馈（这是静态节点，
## 没有 game 引用，只能由舞台推送）。
func tick() -> void:
	var tremor: Vector2 = Vector2(sin(game.shake * 7.0), cos(game.shake * 5.8)) * game.shake * 0.52
	if camera2d != null:
		var rect := _camera_rect
		if rect.size == Vector2.ZERO:
			rect = Rect2(game.camera, game.VIEW_SIZE)
		# Camera2D 的 position 是取景框中心；zoom 决定这块世界矩形怎么装进屏幕。
		camera2d.position = rect.get_center() + tremor
		var screen: Vector2 = viewport.size if viewport != null else game.VIEW_SIZE
		camera2d.zoom = Vector2(screen.x / rect.size.x, screen.y / rect.size.y)
	backdrop.queue_redraw()
	fx.queue_redraw()
	if player != null:
		player.sync()
	_cull_off_screen()


## 隐藏取景框（四周留 96 px 余量）之外的一切外观槽；闸门还要看碎闸板计数：
## gate >= game.broken 才可见，所以碎掉的闸板连占位块一起消失，重开时
## game.broken 归零自动回来。命中闪白与「下一道闸门」提示在此一并推送。
func _cull_off_screen() -> void:
	if cull.is_empty():
		return
	var view := _camera_rect
	if view.size == Vector2.ZERO:
		view = Rect2(game.camera, game.VIEW_SIZE)
	view = view.grow(96.0)
	for entry in cull:
		var art: CanvasItem = entry.art
		var node: Node = entry.node
		# 碎裂后被「退役」的组件已经不在场景树里：跳过，保持隐藏。
		if art == null or not is_instance_valid(art) or not is_instance_valid(node) \
				or not node.is_inside_tree():
			continue
		var rect: Rect2 = node.body_rect() if node.has_method("body_rect") else node.grid_rect()
		var on_screen := view.intersects(rect.grow(64.0))
		var gate: int = entry.gate
		if gate >= 0:
			art.visible = on_screen and gate >= game.broken
			if node.has_method("set_gate_feedback"):
				var flash: bool = game.impact_gate == gate and not game.impact_broke \
					and game.impact_time > 1.54
				node.set_gate_feedback(flash, gate > 0 and gate == game.broken)
		else:
			art.visible = on_screen
		if entry.dock and node.has_method("set_dock_lit"):
			node.set_dock_lit(game.completed)


## Player/Audio 这棵节点树，交给 audio_bank 绑定。
func audio_root() -> Node:
	if player == null:
		return null
	if player.get("audio_root") != null:
		return player.audio_root
	return player.find_child("Audio", true, false)
