class_name PillMaskPreview
extends Control

var mask_color: Color = Color(0.88, 0.20, 0.24, 1.0):
	set(value):
		mask_color = value
		queue_redraw()


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	var cx: float = w * 0.5
	var cy: float = h * 0.50
	var badge_r: float = minf(w, h) * 0.45

	# Background badge
	draw_circle(Vector2(cx, cy), badge_r, Color(0.08, 0.11, 0.17, 0.96))

	# Compact pill head + shoulders cleanly contained inside badge_r
	var pill_w: float = minf(w, h) * 0.34
	var pill_h: float = minf(w, h) * 0.48
	var top_center: Vector2 = Vector2(cx, cy - pill_h * 0.20)
	var bot_center: Vector2 = Vector2(cx, cy + pill_h * 0.20)

	var shade_dark: Color = Color(
		mask_color.r * 0.72,
		mask_color.g * 0.72,
		mask_color.b * 0.72,
		1.0
	)

	# Shoulders tucked well inside badge_r (max dx = 0.62 * pill_w = 0.21*w, dy = +0.29*h -> r_dist = 0.36 < 0.45!)
	var shoulder_pts: PackedVector2Array = PackedVector2Array([
		Vector2(cx - pill_w * 0.68, cy + badge_r * 0.66),
		Vector2(cx - pill_w * 0.48, cy + pill_h * 0.22),
		Vector2(cx + pill_w * 0.48, cy + pill_h * 0.22),
		Vector2(cx + pill_w * 0.68, cy + badge_r * 0.66),
	])
	draw_colored_polygon(shoulder_pts, shade_dark)

	# Pill torso/neck body + rounded dome
	draw_rect(
		Rect2(cx - pill_w * 0.5, top_center.y, pill_w, bot_center.y - top_center.y + pill_w * 0.28),
		mask_color
	)
	draw_circle(top_center, pill_w * 0.5, mask_color)

	# Knit beanie ridge at bottom of mask
	draw_rect(
		Rect2(cx - pill_w * 0.52, bot_center.y + pill_w * 0.10, pill_w * 1.04, pill_w * 0.15),
		shade_dark
	)

	# Mouth hole cutout
	draw_rect(
		Rect2(cx - pill_w * 0.20, cy + pill_h * 0.05, pill_w * 0.40, pill_w * 0.13),
		Color(0.14, 0.10, 0.12, 1.0)
	)

	# Asymmetric protruding Googly Eyes that track mouse cursor
	var mouse_local: Vector2 = get_local_mouse_position()
	var left_eye_pos: Vector2 = Vector2(cx - pill_w * 0.23, top_center.y + pill_w * 0.06)
	var right_eye_pos: Vector2 = Vector2(cx + pill_w * 0.24, top_center.y - pill_w * 0.03)
	var left_r: float = pill_w * 0.21
	var right_r: float = pill_w * 0.17

	draw_circle(left_eye_pos, left_r + 2.0, Color(0.05, 0.05, 0.07, 1.0))
	draw_circle(left_eye_pos, left_r, Color.WHITE)
	draw_circle(right_eye_pos, right_r + 2.0, Color(0.05, 0.05, 0.07, 1.0))
	draw_circle(right_eye_pos, right_r, Color.WHITE)

	var left_dir: Vector2 = (mouse_local - left_eye_pos)
	if left_dir.length() > 1.0:
		left_dir = left_dir.normalized() * (left_r * 0.42)
	else:
		left_dir = Vector2(2.0, 2.0)

	var right_dir: Vector2 = (mouse_local - right_eye_pos)
	if right_dir.length() > 1.0:
		right_dir = right_dir.normalized() * (right_r * 0.42)
	else:
		right_dir = Vector2(-2.0, 2.0)

	draw_circle(left_eye_pos + left_dir, left_r * 0.46, Color(0.06, 0.07, 0.09, 1.0))
	draw_circle(right_eye_pos + right_dir, right_r * 0.48, Color(0.06, 0.07, 0.09, 1.0))

	# Draw crisp white circular frame last on top
	draw_arc(Vector2(cx, cy), badge_r, 0.0, TAU, 40, Color(0.92, 0.95, 1.0, 0.90), 2.2)
