extends RefCounted
## Optional, host-owned TITLE shortcuts. Keep enough room for all native rows.
const MAX_ACTIONS := 2
const ANCHORS := ["START", "CONTINUE", "EXTRA", "CONFIG", "BONUS", "MOD"]


static func normalize(owner: String, local_id: String, caption: String, factory: Callable,
		placement: Dictionary) -> Dictionary:
	var token := RegEx.create_from_string("^[a-z][a-z0-9_-]{0,31}$").search(local_id)
	if token == null or token.get_end() != local_id.length() or not factory.is_valid():
		return {}
	for key: Variant in placement:
		if key not in ["after", "order", "subtitle"]:
			return {}
	var after: Variant = placement.get("after", "MOD")
	var order: Variant = placement.get("order", 0)
	var subtitle: Variant = placement.get("subtitle", "")
	if not after is String or after not in ANCHORS or not order is int or order < -1000 or order > 1000 \
			or not subtitle is String or not _caption_valid(caption, 48, false) \
			or not _caption_valid(subtitle, 48, true):
		return {}
	return {"id": owner + "/" + local_id, "caption": caption.strip_edges(),
		"subtitle": subtitle.strip_edges(), "after": after, "order": order, "factory": factory}


static func _caption_valid(value: String, limit: int, optional: bool) -> bool:
	if value.length() > limit or (not optional and value.strip_edges().is_empty()):
		return false
	for i in value.length():
		var code := value.unicode_at(i)
		if code < 32 or (code >= 127 and code <= 159) or code in [0x2028, 0x2029]:
			return false
	return true


static func grouped(rows: Array[Dictionary], available: Array[String]) -> Dictionary:
	var groups := {}
	for row: Dictionary in rows:
		var anchor := str(row.after)
		if anchor == "EXTRA" and not available.has(anchor):
			anchor = "CONTINUE"
		elif anchor == "MOD" and not available.has(anchor):
			anchor = "BONUS"
		if not available.has(anchor):
			continue
		if not groups.has(anchor):
			groups[anchor] = []
		groups[anchor].append(row)
	for anchor in groups:
		groups[anchor].sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
			return left.order < right.order if left.order != right.order else left.id < right.id)
	return groups
