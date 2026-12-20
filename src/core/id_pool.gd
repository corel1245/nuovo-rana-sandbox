class_name IdPool
extends RefCounted

var _next_body: int = 1
var _next_part: int = 1
var _next_bond: int = 1


func alloc_body_id() -> int:
	var id: int = _next_body
	_next_body += 1
	return id


func alloc_part_id() -> int:
	var id: int = _next_part
	_next_part += 1
	return id


func alloc_bond_id() -> int:
	var id: int = _next_bond
	_next_bond += 1
	return id


func reset() -> void:
	_next_body = 1
	_next_part = 1
	_next_bond = 1