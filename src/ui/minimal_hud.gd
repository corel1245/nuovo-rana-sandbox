class_name MinimalHud
extends CanvasLayer

@export var top_label: Label
@export var prompt_label: Label
@export var charge_bar: ProgressBar
@export var quest_label: Label
@export var mounts_label: Label

var player: PlayerController = null
var grab_controller: GrabController = null
var quest_zone: QuestZone = null


func setup(p_player: PlayerController, p_grab: GrabController, p_quest: QuestZone = null) -> void:
	player = p_player
	grab_controller = p_grab
	quest_zone = p_quest


func _process(_delta: float) -> void:
	if player == null or grab_controller == null:
		return
	var cam_txt: String = "1a" if player.is_first_person() else "3a"
	var orient_txt: String = "ON" if grab_controller.auto_orient else "OFF"
	var free_txt: String = "ON" if grab_controller.free_surface else "OFF"
	if top_label != null:
		top_label.text = "[Q] %s | [V] %s | [T] Orienta:%s | [B] Libero:%s | [Spazio] Salto | [1/2] Telaio | [F3] Aria | [Esc] Mouse" % [
			grab_controller.get_mode_label(),
			cam_txt,
			orient_txt,
			free_txt,
		]
	if prompt_label != null:
		prompt_label.text = grab_controller.get_prompt_text()
	if charge_bar != null:
		var charge: float = player.get_jump_charge_ratio()
		charge_bar.visible = charge > 0.01
		charge_bar.value = charge
	if quest_label != null and quest_zone != null:
		quest_label.text = quest_zone.status_text
	if mounts_label != null:
		if player.chassis_mounts != null:
			mounts_label.text = "Telaio: %s" % player.chassis_mounts.get_slots_summary()
		else:
			mounts_label.text = ""
