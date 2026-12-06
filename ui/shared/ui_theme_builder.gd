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
