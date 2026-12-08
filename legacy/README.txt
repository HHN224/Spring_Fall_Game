这批文件是「瓦片版关卡」的存档，已经不再参与游戏。

现在关卡是纯节点树：res://level/shaft_level.tscn

为什么把它们放这里：
- level/shaft_map.tscn 会让编辑器里出现第二套长得完全不一样的关卡，非常容易看错。
- 目录里有 .gdignore，Godot 会整个忽略它，不会出现在 FileSystem 面板里。

如果想恢复：
1. 删掉 legacy/.gdignore
2. 把 shaft_map.tscn / shaft_room.gd / shaft_tiles.png(+.import) 移回 level/
3. 把 build_level.gd 移回 tools/