extends Control

signal spawn_chosen(point: int)

const Arena = preload("res://src/shared/arena.gd")
const PIXELS := 256
const BLUE := Color("#33baff")
const RED := Color("#ff6275")
const NEUTRAL := Color("#dfd5ad")
const FRAME := Color("#536b72")
static var atlases: Dictionary[int, ImageTexture] = {}

var large := false
var map_id := 0
var limit := 32.0
var terrain: ImageTexture
var positions: Array = []
var objectives: Array = []
var allies := PackedVector2Array()
var player := Vector2.ZERO
var direction := Vector2.UP
var team_color := BLUE
var spawn_team := -1
var spawn_selection := Arena.SPAWN_AUTO
var spawn_bases: Array[Vector3] = []

func set_map(id: int) -> void:
	map_id = id
	limit = Arena.bounds()
	positions = Arena.flags()
	spawn_bases = [Arena.base_spawn(0), Arena.base_spawn(1)]
	if not atlases.has(map_id):
		atlases[map_id] = render_atlas()
	terrain = atlases[map_id]
	queue_redraw()

func map_area() -> Rect2:
	var square := minf(size.x - 20.0, size.y - (120.0 if large else 41.0))
	return Rect2(Vector2((size.x - square) * 0.5, 53.0 if large else 10.0), Vector2.ONE * square)

func set_spawn_mode(team: int, selection: int) -> void:
	spawn_team = team
	spawn_selection = selection
	mouse_filter = Control.MOUSE_FILTER_STOP if team >= 0 else Control.MOUSE_FILTER_IGNORE
	queue_redraw()

func flag_available(index: int, team: int) -> bool:
	return index >= 0 and index < objectives.size() and int(objectives[index][0]) == team

func _gui_input(event: InputEvent) -> void:
	if spawn_team < 0 or not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	var area := map_area()
	var lower := Vector2.ONE * -limit
	var base := spawn_bases[spawn_team]
	if event.position.distance_squared_to(project(area, lower, limit * 2.0, Vector2(base.x, base.z))) < 20.0 * 20.0:
		spawn_chosen.emit(Arena.SPAWN_AUTO if spawn_selection == Arena.SPAWN_BASE else Arena.SPAWN_BASE)
	else:
		for index in range(positions.size()):
			var marker := flag_marker(index, area, lower, limit * 2.0)
			if event.position.distance_squared_to(marker) < 16.0 * 16.0:
				if flag_available(index, spawn_team):
					spawn_chosen.emit(Arena.SPAWN_AUTO if spawn_selection == index else index)
				break
	accept_event()

func track(local: Dictionary, heading: float, actors: Dictionary, own: int) -> void:
	var position: Vector3 = local.p
	player = Vector2(position.x, position.z)
	direction = Vector2(-sin(heading), -cos(heading))
	team_color = BLUE if local.team == 0 else RED
	allies.clear()
	for id: int in actors:
		var actor: Dictionary = actors[id]
		if id != own and actor.team == local.team and actor.hp > 0 and not actor.waiting:
			allies.append(Vector2(actor.p.x, actor.p.z))
	queue_redraw()

func _draw() -> void:
	if terrain == null:
		return
	var square := minf(size.x - 20.0, size.y - (120.0 if large else 41.0))
	if square <= 1.0:
		return
	if large:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.026, 0.045, 0.052, 0.27))
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.032, 0.066, 0.080, 0.95))
	var area := map_area()
	var width := limit * 2.0 if large else (58.0 if map_id == 1 else 40.0)
	var lower := Vector2.ONE * -limit
	if not large:
		lower = (player - Vector2.ONE * width * 0.5).clamp(Vector2.ONE * -limit, Vector2.ONE * (limit - width))
	var source := Rect2(atlas_point(lower), Vector2.ONE * width * PIXELS / (2.0 * limit))
	draw_texture_rect_region(terrain, area, source, Color(1.0, 1.0, 1.0, 0.66) if large else Color.WHITE)
	draw_rect(area, FRAME, false, 1.4)
	for index in range(positions.size()):
		var flag: Vector3 = positions[index]
		var actual := project(area, lower, width, Vector2(flag.x, flag.z))
		var marker := flag_marker(index, area, lower, width)
		if not area.grow(-9).has_point(marker):
			continue
		if marker != actual:
			draw_line(actual, marker, Color("#c4cbc3"), 1.0, true)
		var owner := int(objectives[index][0]) if index < objectives.size() else -1
		var color := NEUTRAL if owner < 0 else (BLUE if owner == 0 else RED)
		if spawn_team >= 0:
			if owner == spawn_team:
				draw_arc(marker, 16.0, 0.0, TAU, 28, Color.WHITE if spawn_selection == index else color, 2.2, true)
			else:
				color = color.darkened(0.39)
		draw_circle(marker, 12.0 if large else 9.0, Color("#162127"))
		draw_circle(marker, 10.0 if large else 7.5, color)
		var radius := 10.0 if large else 7.5
		if index < objectives.size():
			var progress := absf(objectives[index][1])
			if progress > 0.02 and progress < 0.999:
				draw_arc(marker, radius + 3.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 16, color, 2.0, true)
		draw_string(ThemeDB.fallback_font, marker + Vector2(-4, 4), char(65 + index),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13 if large else 10, Color("#111c20"))
		if large and map_id == 1:
			var title: String = Arena.Forest.BASE_NAMES[index]
			var font := ThemeDB.fallback_font
			var text_width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			var label_at := marker + Vector2(16.0 if marker.x + text_width + 19.0 < area.end.x else -text_width - 16.0, 5.0)
			draw_string_outline(font, label_at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color("#172327"))
			draw_string(font, label_at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#eef3e8"))
	for ally in allies:
		var marker := project(area, lower, width, ally)
		if area.grow(-4).has_point(marker):
			draw_circle(marker, 4.2, Color("#131c22"))
			draw_circle(marker, 2.8, team_color)
	var own := project(area, lower, width, player)
	if spawn_team >= 0:
		var base := spawn_bases[spawn_team]
		var marker := project(area, lower, width, Vector2(base.x, base.z))
		var color := BLUE if spawn_team == 0 else RED
		draw_circle(marker, 13.0, Color("#162127"))
		draw_circle(marker, 10.0, color)
		draw_arc(marker, 16.0, 0.0, TAU, 28, Color.WHITE if spawn_selection == Arena.SPAWN_BASE else color, 2.2, true)
		draw_string(ThemeDB.fallback_font, marker + Vector2(18, 5), "База", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	elif area.grow(-3).has_point(own):
		var side := Vector2(-direction.y, direction.x)
		draw_circle(own, 7.0, Color("#15202a"))
		draw_colored_polygon(PackedVector2Array([own + direction * 11.0, own + side * 4.8 - direction * 5.0,
			own - direction * 2.5, own - side * 4.8 - direction * 5.0]), Color("#ffffff"))
	var font := ThemeDB.fallback_font
	draw_string(font, area.position + Vector2(8, 18), "С", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#f0eee3"))
	if large:
		draw_string(font, Vector2(area.position.x, 33), Arena.MAP_NAMES[map_id], HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("#e8f0ee"))
		var help := "ЛКМ по своей базе или флагу · Повторный щелчок — автовыбор" if spawn_team >= 0 else "M / Esc — закрыть  ·  Белый маркер — вы  ·  Точки — союзники"
		draw_string(font, Vector2(area.position.x, area.end.y + 29), help,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("#b7c8c8"))
	else:
		draw_string(font, Vector2(10, area.end.y + 21), "M  ·  Карта", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#aebfc0"))

func project(area: Rect2, lower: Vector2, width: float, at: Vector2) -> Vector2:
	return area.position + (at - lower) / width * area.size

func flag_marker(index: int, area: Rect2, lower: Vector2, width: float) -> Vector2:
	var flag: Vector3 = positions[index]
	var marker := project(area, lower, width, Vector2(flag.x, flag.z))
	# Flags B and C share the same footprint on different floors.
	if large and map_id == 0 and index in [1, 2]:
		marker.x += -18.0 if index == 1 else 18.0
	return marker

func atlas_point(at: Vector2) -> Vector2:
	return (at + Vector2.ONE * limit) / (limit * 2.0) * PIXELS

func render_atlas() -> ImageTexture:
	var image := Image.create_empty(PIXELS, PIXELS, false, Image.FORMAT_RGBA8)
	for z in range(0, PIXELS, 2):
		for x in range(0, PIXELS, 2):
			var world := Vector2(x, z) / PIXELS * (limit * 2.0) - Vector2.ONE * limit
			var height := Arena.ground(world.x, world.y)
			var color := Color("#253a2d").lerp(Color("#596b4a"), clampf(height / 13.0, 0.0, 1.0)) if map_id == 1 else Color("#414a4d")
			if map_id == 1 and Arena.Forest.road_distance(world) < 2.55:
				color = Color("#70674e")
			image.fill_rect(Rect2i(x, z, 2, 2), color)
	if map_id == 1:
		for entry: Array in Arena.Forest.trees:
			var at: Vector3 = entry[0].pose.origin
			paint_box(image, AABB(at - Vector3(1.0, 0.0, 1.0), Vector3(2.0, 0.0, 2.0)), Color("#223526"))
		for entry: Array in Arena.Forest.objects:
			if entry[1] in ["wall", "roof", "crate", "sand"]:
				paint_box(image, entry[0], Color("#788381"))
	else:
		for box: AABB in Arena.Layout.decks:
			paint_box(image, box, Color("#617071"))
		for box: AABB in Arena.Layout.walls:
			paint_box(image, box, Color("#859392"))
	return ImageTexture.create_from_image(image)

func paint_box(image: Image, box: AABB, color: Color) -> void:
	var a := Vector2i(atlas_point(Vector2(box.position.x, box.position.z)))
	var b := Vector2i(atlas_point(Vector2(box.end.x, box.end.z)).ceil())
	var area := Rect2i(a, (b - a).max(Vector2i.ONE)).intersection(Rect2i(0, 0, PIXELS, PIXELS))
	if area.has_area():
		image.fill_rect(area, color)
