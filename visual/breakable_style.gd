@tool
extends RefCounted

## 可破坏物的共同外观标尺。只影响表现，不改变碰撞、动量或破坏门槛。
## 调参集中在这里：能量沿用检查器 threshold / break_energy 的 ½mv²/1000。
## 易碎程度 = clamp((坚固参考值 - 门槛) / (坚固参考值 - 易碎参考值), 0, 1)。
## 门槛低 => 易碎程度高 => 底色深、裂纹多。区间外钳制到端点。
const FRAGILE_ENERGY := 250.0
const TOUGH_ENERGY := 1200.0
const MIN_CRACKS := 0
const MAX_CRACKS := 7
const FRAGILE_COLOR := Color("3e2521")
const TOUGH_COLOR := Color("c99673")
## 裂纹随底色调整对比度：深色木板用亮裂纹，浅色木板用暗裂纹。
const FRAGILE_CRACK_COLOR := Color("bb8460")
const TOUGH_CRACK_COLOR := Color("58382b")
const CRACK_WIDTH := 2.0
const Palette := preload("res://ui/palette.gd")


static func fragility(energy: float) -> float:
	# 防止调参时两参考值相同造成除零；颠倒时自动按低/高重新排序。
	var low := minf(FRAGILE_ENERGY, TOUGH_ENERGY)
	var high := maxf(FRAGILE_ENERGY, TOUGH_ENERGY)
	return clampf((high - energy) / maxf(high - low, 0.00001), 0.0, 1.0)


static func appearance(energy: float) -> Dictionary:
	var amount := fragility(energy)
	var minimum := maxi(mini(MIN_CRACKS, MAX_CRACKS), 0)
	var maximum := maxi(maxi(MIN_CRACKS, MAX_CRACKS), minimum)
	return {"fragility": amount,
		"fill": TOUGH_COLOR.lerp(FRAGILE_COLOR, amount),
		"cracks": roundi(lerpf(float(minimum), float(maximum), amount)),
		"crack_color": TOUGH_CRACK_COLOR.lerp(FRAGILE_CRACK_COLOR, amount),
		"text_color": Palette.PALE if amount > 0.5 else Palette.INK}


## 每一条主裂纹是一条独立折线。均匀排布，按矩形比例画，薄板/竖板不越界。
static func crack_paths(rect: Rect2, count: int) -> Array[PackedVector2Array]:
	var paths: Array[PackedVector2Array] = []
	if count <= 0 or not rect.has_area():
		return paths
	var inset := minf(4.0, minf(rect.size.x, rect.size.y) * 0.12)
	var inner := rect.grow(-inset)
	var spacing := inner.size.x / float(count + 1)
	var amplitude := minf(7.0, spacing * 0.28)
	for i in count:
		var x := inner.position.x + spacing * float(i + 1)
		var direction := 1.0 if i % 2 == 0 else -1.0
		paths.append(PackedVector2Array([
			Vector2(x, inner.position.y),
			Vector2(x - amplitude * direction, inner.position.y + inner.size.y * 0.33),
			Vector2(x + amplitude * 0.3 * direction, inner.position.y + inner.size.y * 0.62),
			Vector2(x - amplitude * 0.7 * direction, inner.end.y)]))
	return paths


static func draw_cracks(c: CanvasItem, rect: Rect2, style: Dictionary) -> void:
	for path in crack_paths(rect, int(style.cracks)):
		c.draw_polyline(path, style.crack_color, CRACK_WIDTH, true)
