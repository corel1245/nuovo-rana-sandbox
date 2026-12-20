class_name InputBootstrap
extends RefCounted


static func ensure_actions() -> void:
	_bind_key(&"move_forward", KEY_W)
	_bind_key(&"move_back", KEY_S)
	_bind_key(&"move_left", KEY_A)
	_bind_key(&"move_right", KEY_D)
	_bind_key(&"jump", KEY_SPACE)
	_bind_key(&"toggle_camera", KEY_V)
	_bind_key(&"cycle_mode", KEY_Q)
	_bind_key(&"rotate_piece", KEY_R)
	_bind_key(&"anchor_quick", KEY_G)
	_bind_key(&"snap_toggle_orient", KEY_T)
	_bind_key(&"snap_toggle_free", KEY_B)
	_bind_key(&"free_rotate", KEY_ALT)
	_bind_key(&"toggle_mouse", KEY_ESCAPE)
	_bind_key(&"mount_slot_1", KEY_1)
	_bind_key(&"mount_slot_2", KEY_2)
	_bind_key(&"toggle_air_debug", KEY_F3)
	_bind_key(&"primary_action", KEY_E)
	_bind_mouse(&"primary_action", MOUSE_BUTTON_LEFT)
	_bind_key(&"secondary_action", KEY_F)
	_bind_mouse(&"secondary_action", MOUSE_BUTTON_RIGHT)


static func _bind_key(action: StringName, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == keycode:
			return
	var k: InputEventKey = InputEventKey.new()
	k.physical_keycode = keycode
	InputMap.action_add_event(action, k)


static func _bind_mouse(action: StringName, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == button:
			return
	var m: InputEventMouseButton = InputEventMouseButton.new()
	m.button_index = button
	InputMap.action_add_event(action, m)