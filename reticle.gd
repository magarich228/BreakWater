extends Control

var impact := 0.0
var eliminated := false
var aimed := false
var show_aim := true
var hurt := 0.0
var hurt_angle := 0.0
var spread := 0.0

func _draw() -> void:
	var center := size * 0.5
	if hurt > 0.0:
		var ring := Color(0.76, 0.21, 0.18, hurt * 0.28)
		draw_arc(center, 44.0, 0.0, TAU, 56, ring, 2.0, true)
		for index in range(-8, 8):
			var angle := hurt_angle + index * 0.068
			var tint := Color("#fd5d48")
			tint.a = hurt * (0.94 - absf(index) * 0.072)
			draw_arc(center, 44.0, angle, angle + 0.046, 4, tint, 4.6, true)
	if not show_aim:
		return
	if not aimed:
		draw_circle(center, 1.65, Color("#f4f3d9"), true, -1.0, true)
		var radius := 4.0 + spread
		for angle in [0.0, PI * 0.5, PI, PI * 1.5]:
			var axis := Vector2.from_angle(angle)
			draw_line(center + axis * radius, center + axis * (radius + 3.2),
				Color(0.94, 0.96, 0.91, 0.68), 1.3, true)
	if impact <= 0.0:
		return
	var color := Color("#d5ff19") if eliminated else Color("#fffcf0")
	color.a = clampf(impact * 8.0, 0, 1)
	var gap := 5.2 + (1.0 - color.a) * 3.0
	if eliminated:
		var ring := color
		ring.a = minf(impact * 1.7, 0.63)
		var radius := 13.0 + (0.48 - impact) * 24.0
		for angle in [0.0, PI * 0.5, PI, PI * 1.5]:
			draw_arc(center, radius, angle - 0.21, angle + 0.21, 12, ring, 2.2, true)
	for side in [-1, 1]:
		for top in [-1, 1]:
			var direction := Vector2(side, top).normalized()
			var tip := center + direction * gap
			var wing := direction.orthogonal() * 2.4
			var base := tip + direction * 5.7
			draw_line(tip, base + wing, color, 1.65, true)
			draw_line(tip, base - wing, color, 1.65, true)
