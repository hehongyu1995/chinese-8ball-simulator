class_name ShotHistory
extends RefCounted

## Stores pre-shot immutable snapshots {state, shot_input} for exact undo/reset (R).

var _stack: Array[Dictionary] = []
var max_entries: int = 64


func clear() -> void:
	_stack.clear()


func size() -> int:
	return _stack.size()


func is_empty() -> bool:
	return _stack.is_empty()


func push(state: Dictionary, shot_input: Dictionary) -> void:
	var entry := {
		"state": state.duplicate(true),
		"shot_input": shot_input.duplicate(true),
	}
	_stack.append(entry)
	if _stack.size() > max_entries:
		_stack.pop_front()


func pop() -> Dictionary:
	if _stack.is_empty():
		return {}
	return _stack.pop_back()


func peek() -> Dictionary:
	if _stack.is_empty():
		return {}
	return (_stack.back() as Dictionary).duplicate(true)
