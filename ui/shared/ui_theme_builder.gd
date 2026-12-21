class_name UIThemeBuilder
extends RefCounted

const BG_DARK: Color = Color(0.05, 0.07, 0.11, 0.88)
const BG_CARD: Color = Color(0.09, 0.12, 0.18, 0.90)
const BG_HEADER: Color = Color(0.12, 0.16, 0.24, 0.95)
const BORDER_WHITE: Color = Color(0.92, 0.96, 1.0, 0.90)
const BORDER_MUTED: Color = Color(0.45, 0.54, 0.68, 0.70)
const ACCENT_GOLD: Color = Color(1.0, 0.82, 0.22, 1.0)
const ACCENT_GREEN: Color = Color(0.26, 0.90, 0.52, 1.0)
const ACCENT_RED: Color = Color(0.96, 0.28, 0.30, 1.0)
const ACCENT_CYAN: Color = Color(0.28, 0.78, 1.0, 1.0)
const ACCENT_PURPLE: Color = Color(0.76, 0.44, 1.0, 1.0)
const TEXT_PRIMARY: Color = Color(0.96, 0.98, 1.0, 1.0)
const TEXT_SECONDARY: Color = Color(0.72, 0.78, 0.88, 1.0)


static func make_panel_style(
	bg_color: Color = BG_DARK,
	border_color: Color = BORDER_WHITE,
	border_width: int = 2,
	corner_radius: int = 6,
	padding: int = 10
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(corner_radius)
	sb.content_margin_left = float(padding)
	sb.content_margin_right = float(padding)
	sb.content_margin_top = float(padding)
	sb.content_margin_bottom = float(padding)
	return sb


static func style_panel(
	panel: PanelContainer,
	bg_color: Color = BG_DARK,
	border_color: Color = BORDER_WHITE,
	border_width: int = 2,
	corner_radius: int = 6,
	padding: int = 10
) -> void:
	if panel == null:
		return
	panel.add_theme_stylebox_override(
		"panel",
		make_panel_style(bg_color, border_color, border_width, corner_radius, padding)
	)


static func style_button(
	btn: Button,
	accent: Color = BORDER_WHITE,
	bg_normal: Color = Color(0.12, 0.16, 0.24, 0.92),
	font_size: int = 16
) -> void:
	if btn == null:
		return
	var normal_sb: StyleBoxFlat = make_panel_style(bg_normal, accent, 2, 5, 8)
	var hover_bg: Color = Color(
		minf(bg_normal.r + 0.10, 1.0),
		minf(bg_normal.g + 0.12, 1.0),
		minf(bg_normal.b + 0.15, 1.0),
		0.98
	)
	var hover_sb: StyleBoxFlat = make_panel_style(hover_bg, Color(1.0, 1.0, 1.0, 1.0), 2, 5, 8)
	var pressed_sb: StyleBoxFlat = make_panel_style(
		Color(accent.r * 0.35, accent.g * 0.35, accent.b * 0.35, 0.98),
		accent,
		2,
		5,
		8
	)
	var disabled_sb: StyleBoxFlat = make_panel_style(
		Color(0.08, 0.09, 0.11, 0.65),
		Color(0.35, 0.38, 0.42, 0.55),
		1,
		5,
		8
	)
	btn.add_theme_stylebox_override("normal", normal_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	btn.add_theme_stylebox_override("disabled", disabled_sb)
	btn.add_theme_color_override("font_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", ACCENT_GOLD)
	btn.add_theme_color_override("font_disabled_color", Color(0.50, 0.53, 0.58, 0.85))
	btn.add_theme_font_size_override("font_size", font_size)


static func style_progress_bar(
	bar: ProgressBar,
	fill_color: Color,
	bg_color: Color = Color(0.04, 0.05, 0.08, 0.90)
) -> void:
	if bar == null:
		return
	var bg_sb: StyleBoxFlat = make_panel_style(bg_color, BORDER_MUTED, 1, 4, 2)
	var fill_sb: StyleBoxFlat = StyleBoxFlat.new()
	fill_sb.bg_color = fill_color
	fill_sb.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg_sb)
	bar.add_theme_stylebox_override("fill", fill_sb)


static func style_line_edit(edit: LineEdit, font_size: int = 15) -> void:
	if edit == null:
		return
	var normal_sb: StyleBoxFlat = make_panel_style(
		Color(0.06, 0.08, 0.13, 0.95),
		BORDER_MUTED,
		1,
		4,
		6
	)
	var focus_sb: StyleBoxFlat = make_panel_style(
		Color(0.08, 0.11, 0.18, 0.98),
		ACCENT_GOLD,
		2,
		4,
		6
	)
	edit.add_theme_stylebox_override("normal", normal_sb)
	edit.add_theme_stylebox_override("focus", focus_sb)
	edit.add_theme_color_override("font_color", TEXT_PRIMARY)
	edit.add_theme_color_override("font_placeholder_color", Color(0.52, 0.58, 0.68, 0.80))
	edit.add_theme_font_size_override("font_size", font_size)


static func _make_slider_grabber_texture(border_col: Color, core_col: Color) -> ImageTexture:
	var w: int = 14
	var h: int = 20
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bg_dark: Color = Color(0.06, 0.09, 0.15, 0.98)
	for y: int in range(h):
		for x: int in range(w):
			var is_corner_cut: bool = (
				(x == 0 or x == w - 1) and (y == 0 or y == h - 1)
			)
			if is_corner_cut:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
			elif x <= 1 or x >= w - 2 or y <= 1 or y >= h - 2:
				img.set_pixel(x, y, border_col)
			elif x >= 5 and x <= 8 and y >= 5 and y <= h - 6:
				img.set_pixel(x, y, core_col)
			else:
				img.set_pixel(x, y, bg_dark)
	return ImageTexture.create_from_image(img)


static func _make_switch_pill_texture(is_on: bool) -> ImageTexture:
	var w: int = 34
	var h: int = 18
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var track_bg: Color = Color(0.10, 0.34, 0.22, 0.98) if is_on else Color(0.07, 0.10, 0.16, 0.96)
	var border_c: Color = ACCENT_GREEN if is_on else BORDER_MUTED
	var knob_c: Color = Color(0.92, 1.0, 0.95, 1.0) if is_on else Color(0.56, 0.64, 0.76, 0.95)
	var knob_cx: float = float(w - 9) if is_on else 8.5
	var knob_cy: float = float(h) * 0.5 - 0.5
	for y: int in range(h):
		for x: int in range(w):
			var corner_out: bool = (
				((x == 0 or x == w - 1) and (y <= 1 or y >= h - 2))
				or ((x == 1 or x == w - 2) and (y == 0 or y == h - 1))
			)
			if corner_out:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var dx: float = float(x) - knob_cx
			var dy: float = float(y) - knob_cy
			if dx * dx + dy * dy <= 23.0:
				img.set_pixel(x, y, knob_c)
			elif x <= 1 or x >= w - 2 or y <= 1 or y >= h - 2:
				img.set_pixel(x, y, border_c)
			else:
				img.set_pixel(x, y, track_bg)
	return ImageTexture.create_from_image(img)


static func style_slider(
	slider: Slider,
	accent: Color = ACCENT_CYAN,
	fill_bg: Color = Color(0.14, 0.54, 0.80, 0.96)
) -> void:
	if slider == null:
		return
	var track_sb: StyleBoxFlat = StyleBoxFlat.new()
	track_sb.bg_color = Color(0.05, 0.08, 0.14, 0.96)
	track_sb.border_color = BORDER_MUTED
	track_sb.set_border_width_all(1)
	track_sb.set_corner_radius_all(4)
	track_sb.content_margin_top = 5.0
	track_sb.content_margin_bottom = 5.0
	track_sb.content_margin_left = 4.0
	track_sb.content_margin_right = 4.0

	var fill_sb: StyleBoxFlat = StyleBoxFlat.new()
	fill_sb.bg_color = fill_bg
	fill_sb.border_color = accent
	fill_sb.set_border_width_all(1)
	fill_sb.set_corner_radius_all(4)
	fill_sb.content_margin_top = 5.0
	fill_sb.content_margin_bottom = 5.0

	var fill_hi_sb: StyleBoxFlat = StyleBoxFlat.new()
	fill_hi_sb.bg_color = fill_bg.lightened(0.16)
	fill_hi_sb.border_color = Color.WHITE
	fill_hi_sb.set_border_width_all(1)
	fill_hi_sb.set_corner_radius_all(4)
	fill_hi_sb.content_margin_top = 5.0
	fill_hi_sb.content_margin_bottom = 5.0

	slider.add_theme_stylebox_override("slider", track_sb)
	slider.add_theme_stylebox_override("grabber_area", fill_sb)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill_hi_sb)
	slider.add_theme_icon_override("grabber", _make_slider_grabber_texture(accent, ACCENT_GOLD))
	slider.add_theme_icon_override("grabber_highlight", _make_slider_grabber_texture(Color.WHITE, ACCENT_GOLD))
	slider.add_theme_icon_override("grabber_disabled", _make_slider_grabber_texture(BORDER_MUTED, BORDER_MUTED))


static func style_check_button(
	chk: Button,
	is_on: bool = false,
	on_text: String = "Đang Bật",
	off_text: String = "Đang Tắt",
	font_size: int = 13
) -> void:
	if chk == null:
		return
	var on_tex: ImageTexture = _make_switch_pill_texture(true)
	var off_tex: ImageTexture = _make_switch_pill_texture(false)
	chk.add_theme_icon_override("checked", on_tex)
	chk.add_theme_icon_override("unchecked", off_tex)
	chk.add_theme_icon_override("checked_disabled", on_tex)
	chk.add_theme_icon_override("unchecked_disabled", off_tex)
	refresh_check_button_state(chk, is_on, on_text, off_text, font_size)


static func refresh_check_button_state(
	chk: Button,
	is_on: bool,
	on_text: String = "Đang Bật",
	off_text: String = "Đang Tắt",
	font_size: int = 13
) -> void:
	if chk == null:
		return
	chk.text = on_text if is_on else off_text
	var accent: Color = ACCENT_GREEN if is_on else BORDER_MUTED
	var bg_col: Color = Color(0.08, 0.22, 0.15, 0.95) if is_on else Color(0.07, 0.10, 0.16, 0.92)
	var txt_col: Color = ACCENT_GREEN if is_on else TEXT_SECONDARY
	var normal_sb: StyleBoxFlat = make_panel_style(bg_col, accent, 1, 5, 5)
	var hover_sb: StyleBoxFlat = make_panel_style(bg_col.lightened(0.10), Color.WHITE, 1, 5, 5)
	chk.add_theme_stylebox_override("normal", normal_sb)
	chk.add_theme_stylebox_override("pressed", normal_sb)
	chk.add_theme_stylebox_override("hover", hover_sb)
	chk.add_theme_stylebox_override("hover_pressed", hover_sb)
	chk.add_theme_stylebox_override("focus", hover_sb)
	chk.add_theme_color_override("font_color", txt_col)
	chk.add_theme_color_override("font_pressed_color", txt_col)
	chk.add_theme_color_override("font_hover_color", Color.WHITE)
	chk.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	chk.add_theme_color_override("font_focus_color", txt_col)
	chk.add_theme_font_size_override("font_size", font_size)


static func style_scrollbar(scroll: ScrollContainer, accent: Color = ACCENT_CYAN) -> void:
	if scroll == null:
		return
	var vbar: VScrollBar = scroll.get_v_scroll_bar()
	if vbar == null:
		return
	vbar.custom_minimum_size.x = 8.0
	var track_sb: StyleBoxFlat = StyleBoxFlat.new()
	track_sb.bg_color = Color(0.04, 0.06, 0.11, 0.92)
	track_sb.set_corner_radius_all(4)
	track_sb.content_margin_left = 4.0
	track_sb.content_margin_right = 4.0

	var grab_sb: StyleBoxFlat = StyleBoxFlat.new()
	grab_sb.bg_color = Color(0.20, 0.36, 0.54, 0.92)
	grab_sb.set_corner_radius_all(4)

	var grab_hi_sb: StyleBoxFlat = StyleBoxFlat.new()
	grab_hi_sb.bg_color = accent
	grab_hi_sb.set_corner_radius_all(4)

	var grab_pr_sb: StyleBoxFlat = StyleBoxFlat.new()
	grab_pr_sb.bg_color = ACCENT_GOLD
	grab_pr_sb.set_corner_radius_all(4)

	vbar.add_theme_stylebox_override("scroll", track_sb)
	vbar.add_theme_stylebox_override("grabber", grab_sb)
	vbar.add_theme_stylebox_override("grabber_highlight", grab_hi_sb)
	vbar.add_theme_stylebox_override("grabber_pressed", grab_pr_sb)
