extends Control

@onready var text_label = $Panel/VBoxContainer/DialogueText
@onready var speaker_label = $Panel/VBoxContainer/SpeakerLabel
@onready var choices_container = $Panel/VBoxContainer/ChoicesContainer
@onready var panel = $Panel

var dialogue_data: Dictionary = {}
var current_node_id: String = ""
var current_line_index: int = 0

signal dialogue_finished
signal trigger_cutscene(node_id: String)

func _ready():
    hide()
    # Read the JSON file
    var path = "res://dialogue_tree_chapter1.json"
    if FileAccess.file_exists(path):
        var file = FileAccess.open(path, FileAccess.READ)
        var text = file.get_as_text()
        var parsed = JSON.parse_string(text)
        if typeof(parsed) == TYPE_DICTIONARY:
            dialogue_data = parsed

func start_dialogue(node_id: String = ""):
    if dialogue_data.is_empty():
        return
        
    if node_id == "":
        current_node_id = dialogue_data.get("start", "")
    else:
        current_node_id = node_id
        
    current_line_index = 0
    show()
    Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
    _display_current_line()

func _input(event):
    if not visible:
        return
        
    # Advance dialogue on click or space
    if event.is_action_pressed("ui_accept") or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
        var node = dialogue_data["nodes"].get(current_node_id, {})
        var lines = node.get("lines", [])
        
        # If there are choices and we are at the end, don't advance automatically
        if current_line_index >= lines.size() - 1 and node.has("choices"):
            return
            
        _advance_dialogue()

func _display_current_line():
    # Clear previous choices
    for child in choices_container.get_children():
        child.queue_free()
        
    var node = dialogue_data["nodes"].get(current_node_id, {})
    if node.is_empty():
        _end_dialogue()
        return
        
    var lines = node.get("lines", [])
    if current_line_index < lines.size():
        var line = lines[current_line_index]
        var speaker_id = line.get("speaker", "")
        var characters = dialogue_data.get("characters", {})
        
        if characters.has(speaker_id):
            var char_info = characters[speaker_id]
            speaker_label.text = char_info.get("name", "Unknown")
            speaker_label.modulate = Color(char_info.get("color", "#ffffff"))
        else:
            speaker_label.text = speaker_id.capitalize()
            speaker_label.modulate = Color.WHITE
            
        text_label.text = line.get("text", "")
        
        # If this is the last line and there are choices, show them
        if current_line_index == lines.size() - 1 and node.has("choices"):
            _show_choices(node["choices"])
            
    elif not node.has("choices"):
        # We finished lines and there are no choices, go to 'next'
        var next_node = node.get("next")
        if next_node:
            current_node_id = next_node
            current_line_index = 0
            _display_current_line()
        else:
            _end_dialogue()

func _transition_to_node(next_node_id: String):
    var next_data = dialogue_data["nodes"].get(next_node_id, {})
    if next_data.has("cutscene") and next_data["cutscene"] == true:
        hide()
        Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
        emit_signal("trigger_cutscene", next_node_id)
    else:
        current_node_id = next_node_id
        current_line_index = 0
        _display_current_line()

func _advance_dialogue():
    var node = dialogue_data["nodes"].get(current_node_id, {})
    var lines = node.get("lines", [])
    
    if current_line_index < lines.size() - 1:
        current_line_index += 1
        _display_current_line()
    elif not node.has("choices"):
        # Transition to next node
        var next_node = node.get("next")
        
        # Apply effects if leaving a node
        if node.has("effects"):
            GameState.process_effects(node["effects"])
            
        if next_node:
            _transition_to_node(next_node)
        else:
            _end_dialogue()

func _show_choices(choices: Array):
    for choice in choices:
        var btn = Button.new()
        btn.text = choice.get("label", "")
        btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
        btn.pressed.connect(_on_choice_selected.bind(choice))
        choices_container.add_child(btn)

func _on_choice_selected(choice: Dictionary):
    # Apply effects from choice
    if choice.has("effects"):
        GameState.process_effects(choice["effects"])
        
    var next_node = choice.get("next")
    if next_node:
        _transition_to_node(next_node)
    else:
        _end_dialogue()

func _end_dialogue():
    hide()
    Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
    emit_signal("dialogue_finished")
