extends Node

@onready var sedan: Node3D = $"../Sedan"
@onready var elias: Node3D = $"../Elias"
@onready var dialogue_ui = $"../DialogueUI"

func _ready():
    dialogue_ui.connect("trigger_cutscene", Callable(self, "_on_trigger_cutscene"))
    # Elias and Sedan are hidden initially
    if sedan: sedan.hide()
    if elias: elias.hide()

func _on_trigger_cutscene(node_id: String):
    if node_id == "the_hit":
        trigger_hit_and_run()

func trigger_hit_and_run():
    if not sedan or not elias: return
    
    sedan.show()
    elias.show()
    
    # Position Elias in the middle of the road
    elias.global_position = Vector3(2, 1, -10)
    
    # Position Sedan far away
    sedan.global_position = Vector3(2, 1, -50)
    
    # Tween the Sedan to hit Elias
    var tween = create_tween()
    tween.tween_property(sedan, "global_position", Vector3(2, 1, -8), 1.0)
    tween.tween_callback(Callable(self, "_on_hit"))

func _on_hit():
    # Throw Elias
    var tween = create_tween()
    tween.tween_property(elias, "global_position", Vector3(4, 1, -6), 0.5)
    tween.tween_property(elias, "rotation_degrees", Vector3(90, 0, 0), 0.5)
    
    # After hitting, wait 1.5 seconds then resume dialogue
    await get_tree().create_timer(1.5).timeout
    dialogue_ui.start_dialogue("the_hit")
