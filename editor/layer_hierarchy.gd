extends RefCounted

const MAX_DEPTH := 3

static func paths(model: Dictionary) -> Dictionary:
	var parents := {}
	for part in model.parts: parents[part.id] = str(part.parent)
	var result := {}
	for id in parents:
		var path := PackedStringArray([id])
		var parent: String = parents[id]
		while not parent.is_empty() and not path.has(parent):
			path.insert(0, parent)
			parent = parents.get(parent, "")
		result[id] = path
	return result

static func display_parent(path: PackedStringArray) -> String:
	return "" if path.size() < 2 else path[mini(path.size() - 2, MAX_DEPTH - 2)]

static func can_attach(lineages: Dictionary, id: String, parent: String) -> bool:
	if not lineages.has(id): return false
	if parent.is_empty(): return true
	var path: PackedStringArray = lineages.get(parent, PackedStringArray())
	if path.is_empty() or path.has(id): return false
	for branch: PackedStringArray in lineages.values():
		var index := branch.find(id)
		if index >= 0 and path.size() + branch.size() - index > MAX_DEPTH: return false
	return true
