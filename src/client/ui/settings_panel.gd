extends ColorRect

signal changed
signal closed

const Preferences = preload("res://src/client/ui/preferences.gd")
var capture := ""
var buttons := {}
var sliders := {}
var toggles := {}
var hint := Label.new()

func _ready() -> void:
	color = Color("#071018ea")
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	add_child(margin)
	margin.anchor_left = 0.14
	margin.anchor_right = 0.86
	margin.anchor_top = 0.08
	margin.anchor_bottom = 0.92
	var column := VBoxContainer.new()
	margin.add_child(column)
	column.add_child(make_label("Настройки", 28))
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(tabs)
	var mouse := page(tabs,"Мышь")
	slider(mouse,"sensitivity","Чувствительность",0.15,3.0,0.05)
	slider(mouse,"ads","Множитель при прицеливании",0.15,3.0,0.05)
	check(mouse,"invert_y","Инвертировать вертикальную ось")
	var controls := page(tabs,"Управление")
	hint.text = "Выбери действие и нажми нужную кнопку."
	controls.add_child(hint)
	for entry in Preferences.CONTROLS:
		var action: String = entry[0]
		var button := Button.new()
		button.custom_minimum_size.x = 135
		buttons[action] = button
		row(controls,entry[1],button)
		button.pressed.connect(func():
			capture = action
			hint.text = "Нажми клавишу или кнопку мыши. Esc отменяет назначение."
			refresh())
	var audio := page(tabs,"Звук")
	slider(audio,"master","Общая громкость",0,100,1)
	slider(audio,"effects","Эффекты",0,100,1)
	slider(audio,"radio","Оповещения",0,100,1)
	var screen := page(tabs,"Экран")
	check(screen,"fullscreen","Полноэкранный режим")
	check(screen,"fps","Показывать FPS")
	check(screen,"shadows","Тени от солнца")
	slider(screen,"fov","Угол обзора",70,105,1)
	slider(screen,"fps_limit","Ограничение FPS",0,240,30)
	var footer := HBoxContainer.new()
	column.add_child(footer)
	var reset := Button.new()
	reset.text = "Сбросить настройки"
	footer.add_child(reset)
	reset.pressed.connect(reset_settings)
	var close := Button.new()
	close.text = "Готово"
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(space)
	close.custom_minimum_size.x = 130
	footer.add_child(close)
	close.pressed.connect(close_panel)
	refresh()
	hide()

func make_label(value: String, font_size := 18) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size",font_size)
	return label

func page(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["top","bottom","left","right"]:
		margin.add_theme_constant_override("margin_"+side,16)
	scroll.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",10)
	margin.add_child(column)
	return column

func row(parent: VBoxContainer, title: String, control: Control) -> void:
	var line := HBoxContainer.new()
	parent.add_child(line)
	var caption := make_label(title)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_child(caption)
	line.add_child(control)

func slider(parent: VBoxContainer, key: String, title: String, minimum: float, maximum: float, step: float) -> void:
	var input := HSlider.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = step
	input.custom_minimum_size.x = 146
	var control := HBoxContainer.new()
	control.add_child(input)
	var reading := make_label("",16)
	reading.custom_minimum_size.x = 54
	control.add_child(reading)
	sliders[key] = [input,reading]
	row(parent,title,control)
	input.value_changed.connect(func(value: float):
		Preferences.values[key] = value
		update_reading(key)
		apply_change())

func update_reading(key: String) -> void:
	var value: float = Preferences.values[key]
	var suffix := "%"
	match key:
		"sensitivity", "ads":
			sliders[key][1].text = "%.2f×" % value
			return
		"fov": suffix = "°"
		"fps_limit":
			if is_zero_approx(value):
				sliders[key][1].text = "Выкл."
				return
			suffix = ""
	sliders[key][1].text = "%d%s" % [int(value),suffix]

func check(parent: VBoxContainer, key: String, title: String) -> void:
	var button := CheckButton.new()
	button.text = title
	parent.add_child(button)
	toggles[key] = button
	button.toggled.connect(func(enabled: bool):
		Preferences.values[key] = enabled
		apply_change())

func refresh() -> void:
	for action in buttons:
		buttons[action].text = "Нажми кнопку…" if capture==action else Preferences.binding_text(action)
	for key in sliders:
		sliders[key][0].set_value_no_signal(Preferences.values[key])
		update_reading(key)
	for key in toggles:
		toggles[key].set_pressed_no_signal(Preferences.values[key])

func apply_change() -> void:
	changed.emit()

func reset_settings() -> void:
	Preferences.values = Preferences.DEFAULTS.duplicate()
	for entry in Preferences.CONTROLS:
		Preferences.bind(entry[0],entry[2])
	capture = ""
	hint.text = "Восстановлены настройки по умолчанию."
	refresh()
	apply_change()

func close_panel() -> void:
	capture = ""
	Preferences.save()
	hide()
	refresh()
	closed.emit()

func handle_event(event: InputEvent) -> bool:
	if not visible:
		return false
	if capture.is_empty():
		if event.is_pressed() and not event.is_echo() and Preferences.event_for(event,"pause"):
			close_panel()
			return true
		return false
	if not (event is InputEventKey or event is InputEventMouseButton):
		return false
	if not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventKey and event.physical_keycode == KEY_ESCAPE:
		capture = ""
		hint.text = "Назначение отменено."
		refresh()
		return true
	var code: int = event.physical_keycode if event is InputEventKey else -event.button_index
	if code == 0 or code in [-4,-5,-6,-7]:
		return true
	var previous: int = Preferences.bindings[capture]
	for key in Preferences.bindings:
		if key != capture and Preferences.bindings[key] == code:
			Preferences.bind(key,previous)
			break
	Preferences.bind(capture,code)
	capture = ""
	hint.text = "Назначение сохранено."
	Preferences.save()
	refresh()
	return true
