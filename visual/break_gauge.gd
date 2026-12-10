@tool
extends RefCounted

## Use the same energy scale as the web level editor.
const TICKS := [250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0]
const BACK := Color("10191e")
const REQUIRED := Color("f4b75b")
const VALID := Color("7ee6bd")
const OVER := Color("72363e")
const LIMIT := Color("ff6e69")
const LABEL := Color("fff2d4")


static func scale_position(energy: float) -> float:
	return clampf(log(1.0 + maxf(energy, 0.0) / 125.0) / log(1.0 + 20000.0 / 125.0), 0.0, 1.0)


static func draw_on(canvas: CanvasItem, rect: Rect2, minimum: float, maximum: float,
		direction := "") -> void:
	if not rect.has_area():
		return
	var inset := minf(4.0, rect.size.x * 0.08)
	var length := clampf(rect.size.x - 2.0 * inset, 0.5, 88.0)
	var left := rect.position.x + (rect.size.x - length) * 0.5
	var top := rect.position.y + minf(3.0, maxf(0.0, (rect.size.y - 3.0) * 0.2))
	var height := clampf(rect.size.y * 0.23, 3.0, 6.0)
	var min_x := left + length * scale_position(minimum)
	var max_x := left + length * (scale_position(maximum) if maximum > 0.0 else 1.0)

	canvas.draw_rect(Rect2(left - 1, top - 1, length + 2, height + 2), BACK)
	canvas.draw_rect(Rect2(left, top, min_x - left, height), REQUIRED)
	if maximum <= 0.0 or maximum >= minimum:
		canvas.draw_rect(Rect2(min_x, top, max_x - min_x, height), VALID)
	if maximum > 0.0:
		canvas.draw_rect(Rect2(max_x, top, left + length - max_x, height), OVER)
	if length >= 33.0:
		for tick: float in TICKS:
			var x := left + length * scale_position(tick)
			canvas.draw_rect(Rect2(x, top, 1, height), Color(0.035, 0.063, 0.098, 0.52))
	canvas.draw_rect(Rect2(min_x - 0.5, top - 1, 1, height + 2), LABEL)
	if maximum > 0.0:
		canvas.draw_rect(Rect2(max_x - 0.7, top - 1, 1.4, height + 2), LIMIT)

	var min_text := str(snappedf(minimum, 0.1))
	var max_text := str(snappedf(maximum, 0.1))
	var label := "%s–%s" % [min_text, max_text] if maximum > 0.0 else "%s+" % min_text
	if not direction.is_empty():
		label = direction + " " + label
	var font := ThemeDB.fallback_font
	var font_size := 9
	var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 5.0
	if label_width > length:
		label = direction
		label_width = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 5.0
	var label_y := top + height + 1.0
	if not label.is_empty() and label_width <= length and label_y + 9.0 <= rect.end.y + 1.0:
		canvas.draw_rect(Rect2(left, label_y, label_width, 9), BACK)
		canvas.draw_string(font, Vector2(left + 2, label_y + 7.5), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL)
