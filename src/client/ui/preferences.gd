extends RefCounted

const PATH := "user://settings.cfg"
const CONTROLS := [
	["forward","Вперёд",KEY_W], ["back","Назад",KEY_S], ["left","Влево",KEY_A], ["right","Вправо",KEY_D],
	["sprint","Спринт",KEY_SHIFT], ["crouch","Присесть",KEY_CTRL], ["crouch_alt","Присесть (доп.)",KEY_C],
	["prone","Лечь",KEY_Z], ["jump","Прыжок / тормоз",KEY_SPACE], ["reload","Перезарядка",KEY_R],
	["lean_left","Наклон влево",KEY_Q], ["lean_right","Наклон вправо",KEY_E],
	["primary","Основное оружие",KEY_1], ["sidearm","Пистолет",KEY_2], ["knife","Нож",KEY_3], ["utility","Граната",KEY_4], ["special","Спецснаряжение",KEY_5],
	["throw","Быстрый бросок",KEY_G], ["fire_mode","Режим стрельбы",KEY_B], ["use","Взаимодействие",KEY_F],
	["map","Карта",KEY_M], ["scores","Таблица счёта",KEY_TAB], ["fullscreen","Полный экран",KEY_F11],
	["pause","Пауза",KEY_ESCAPE], ["fire","Стрельба / быстрый удар",-MOUSE_BUTTON_LEFT], ["aim","Прицеливание / колющий удар",-MOUSE_BUTTON_RIGHT]
]
const DEFAULTS := {"sensitivity":1.0, "ads":1.0, "invert_y":false, "master":100.0,
	"effects":100.0, "radio":100.0, "fullscreen":true, "fps":true, "shadows":true, "fov":79.0, "fps_limit":0.0}
static var values := DEFAULTS.duplicate()
static var bindings := {}

static func load_settings() -> void:
	var file := ConfigFile.new()
	file.load(PATH)
	for key in DEFAULTS:
		var value: Variant = file.get_value("settings",key,DEFAULTS[key])
		values[key] = value if typeof(value)==typeof(DEFAULTS[key]) else DEFAULTS[key]
	var old_slots := not file.has_section_key("controls", "knife")
	var codes := {}
	var migrated: Array = []
	for entry in CONTROLS:
		var code: int = file.get_value("controls", entry[0], entry[2])
		if old_slots and (entry[0] == "knife" or (entry[0] == "utility" and code == KEY_3)
				or (entry[0] == "special" and code == KEY_4)):
			migrated.append(entry)
		else:
			codes[entry[0]] = code if code != 0 and code >= -9 else entry[2]
	for entry in migrated:
		var code: int = entry[2]
		for candidate: int in [code, KEY_KP_3, KEY_KP_4, KEY_KP_5, KEY_6, KEY_7, KEY_8, KEY_9]:
			if candidate not in codes.values():
				code = candidate
				break
		codes[entry[0]] = code
	for entry in CONTROLS:
		bind(entry[0], codes[entry[0]])

static func save() -> void:
	var file := ConfigFile.new()
	for key in values:
		file.set_value("settings",key,values[key])
	for key in bindings:
		file.set_value("controls",key,bindings[key])
	file.save(PATH)

static func bind(action: String, code: int) -> void:
	var name := StringName("bw_"+action)
	if not InputMap.has_action(name):
		InputMap.add_action(name)
	Input.action_release(name)
	InputMap.action_erase_events(name)
	var event: InputEvent
	if code < 0:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = -code as MouseButton
		event = mouse
	else:
		var key := InputEventKey.new()
		key.physical_keycode = code as Key
		event = key
	InputMap.action_add_event(name,event)
	bindings[action] = code

static func pressed(action: String) -> bool:
	return Input.is_action_pressed("bw_"+action)

static func event_for(event: InputEvent, action: String) -> bool:
	return event.is_action("bw_"+action)

static func binding_text(action: String) -> String:
	var code: int = bindings[action]
	if code < 0:
		return {1:"ЛКМ",2:"ПКМ",3:"Средняя"}.get(-code,"Мышь %d" % -code)
	return OS.get_keycode_string(code as Key) if DisplayServer.get_name() == "headless" else OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(code as Key))
