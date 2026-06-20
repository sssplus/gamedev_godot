extends Node

# Player Stats
var morality_score: int = 0  # + is Clean Cop, - is Corrupt Cop
var cash: int = 0
var respect: int = 0

# Story Progression & Inventory
var flags: Array[String] = []
var inventory: Array[String] = []

signal state_changed

func add_morality(amount: int):
    morality_score += amount
    emit_signal("state_changed")

func add_cash(amount: int):
    cash += amount
    emit_signal("state_changed")

func add_respect(amount: int):
    respect += amount
    emit_signal("state_changed")

func set_flag(flag_name: String):
    if not flag_name in flags:
        flags.append(flag_name)
    emit_signal("state_changed")

func has_flag(flag_name: String) -> bool:
    return flag_name in flags

func add_to_inventory(item: String):
    if not item in inventory:
        inventory.append(item)
    emit_signal("state_changed")

func has_item(item: String) -> bool:
    return item in inventory

func process_effects(effects: Dictionary):
    if effects.has("morality"):
        add_morality(int(effects["morality"]))
    if effects.has("cash"):
        add_cash(int(effects["cash"]))
    if effects.has("respect"):
        add_respect(int(effects["respect"]))
    if effects.has("flags"):
        for flag in effects["flags"]:
            set_flag(flag)
    if effects.has("inventory_add"):
        for item in effects["inventory_add"]:
            add_to_inventory(item)
