extends StaticBody3D

@export var dialogue_start_node: String = "vinnie_encounter"

func interact():
    var ui = get_tree().root.get_node("Main/DialogueUI")
    if ui and ui.has_method("start_dialogue"):
        ui.start_dialogue(dialogue_start_node)
