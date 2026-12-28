@tool
extends RefCounted

const SceneHandler = preload("scene_handler.gd")


static func handle_tilemap(plugin: EditorPlugin, payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var node_path := String(payload.get("node_path", "")).strip_edges()
	var node := SceneHandler.find_node(root, node_path)
	if not (node is TileMapLayer):
		return {"status": 404, "data": {"ok": false, "error": "TileMapLayer not found at: %s" % node_path}}

	var layer := node as TileMapLayer
	var action := String(payload.get("action", "info")).strip_edges().to_lower()

	match action:
		"info":
			var used := layer.get_used_cells()
			var rect := layer.get_used_rect()
			var sources: Array[Dictionary] = []
			if layer.tile_set != null:
				for i in range(layer.tile_set.get_source_count()):
					var sid := layer.tile_set.get_source_id(i)
					var src := layer.tile_set.get_source(sid)
					sources.append({
						"source_id": sid,
						"type": src.get_class() if src != null else "",
						"name": src.resource_name if src != null else "",
					})
			return {
				"status": 200,
				"data": {
					"ok": true,
					"node_path": node_path,
					"used_cell_count": used.size(),
					"used_rect": {"x": rect.position.x, "y": rect.position.y, "width": rect.size.x, "height": rect.size.y},
					"tile_set": layer.tile_set.resource_path if layer.tile_set != null else "",
					"sources": sources,
				},
			}
		"get_cells":
			var limit := clampi(int(payload.get("limit", 500)), 1, 5000)
			var cells_out: Array[Dictionary] = []
			for coords in layer.get_used_cells():
				if cells_out.size() >= limit:
					break
				cells_out.append({
					"x": coords.x,
					"y": coords.y,
					"source_id": layer.get_cell_source_id(coords),
					"atlas_x": layer.get_cell_atlas_coords(coords).x,
					"atlas_y": layer.get_cell_atlas_coords(coords).y,
					"alt": layer.get_cell_alternative_tile(coords),
				})
			return {"status": 200, "data": {"ok": true, "count": cells_out.size(), "cells": cells_out}}
		"set_cells":
			var cells_raw: Variant = payload.get("cells", [])
			if not (cells_raw is Array) or (cells_raw as Array).is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing non-empty 'cells' array"}}
			var before_data := layer.tile_map_data.duplicate()
			for c in (cells_raw as Array):
				if c is Dictionary:
					var d := c as Dictionary
					var pos := Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))
					var sid := int(d.get("source_id", 0))
					var atlas := Vector2i(int(d.get("atlas_x", 0)), int(d.get("atlas_y", 0)))
					var alt := int(d.get("alt", 0))
					layer.set_cell(pos, sid, atlas, alt)
			var after_data := layer.tile_map_data.duplicate()
			_record_tilemap_undo(plugin, root, layer, "Godot Antigravity MCP: Paint TileMapLayer", before_data, after_data)
			return {"status": 200, "data": {"ok": true, "painted": (cells_raw as Array).size()}}
		"fill_rect":
			var x0 := int(payload.get("x", 0))
			var y0 := int(payload.get("y", 0))
			var w := clampi(int(payload.get("width", 1)), 1, 256)
			var h := clampi(int(payload.get("height", 1)), 1, 256)
			var sid := int(payload.get("source_id", 0))
			var atlas := Vector2i(int(payload.get("atlas_x", 0)), int(payload.get("atlas_y", 0)))
			var alt := int(payload.get("alt", 0))
			var before_data := layer.tile_map_data.duplicate()
			for y in range(y0, y0 + h):
				for x in range(x0, x0 + w):
					layer.set_cell(Vector2i(x, y), sid, atlas, alt)
			var after_data := layer.tile_map_data.duplicate()
			_record_tilemap_undo(plugin, root, layer, "Godot Antigravity MCP: Fill TileMapLayer Rect", before_data, after_data)
			return {"status": 200, "data": {"ok": true, "painted": w * h}}
		"erase_cells":
			var cells_raw: Variant = payload.get("cells", [])
			if not (cells_raw is Array):
				return {"status": 400, "data": {"ok": false, "error": "Missing 'cells' array"}}
			var before_data := layer.tile_map_data.duplicate()
			for c in (cells_raw as Array):
				if c is Dictionary:
					layer.erase_cell(Vector2i(int((c as Dictionary).get("x", 0)), int((c as Dictionary).get("y", 0))))
			var after_data := layer.tile_map_data.duplicate()
			_record_tilemap_undo(plugin, root, layer, "Godot Antigravity MCP: Erase TileMapLayer Cells", before_data, after_data)
			return {"status": 200, "data": {"ok": true, "erased": (cells_raw as Array).size()}}
		"clear":
			var before_data := layer.tile_map_data.duplicate()
			layer.clear()
			var after_data := layer.tile_map_data.duplicate()
			_record_tilemap_undo(plugin, root, layer, "Godot Antigravity MCP: Clear TileMapLayer", before_data, after_data)
			return {"status": 200, "data": {"ok": true, "cleared": true}}
		"terrain_connect":
			var cells_raw: Variant = payload.get("cells", [])
			var terrain_set := int(payload.get("terrain_set", 0))
			var terrain := int(payload.get("terrain", 0))
			var ignore_empty := bool(payload.get("ignore_empty_terrains", true))
			var coords: Array[Vector2i] = []
			if cells_raw is Array:
				for c in (cells_raw as Array):
					if c is Dictionary:
						coords.append(Vector2i(int((c as Dictionary).get("x", 0)), int((c as Dictionary).get("y", 0))))
			var before_data := layer.tile_map_data.duplicate()
			layer.set_cells_terrain_connect(coords, terrain_set, terrain, ignore_empty)
			var after_data := layer.tile_map_data.duplicate()
			_record_tilemap_undo(plugin, root, layer, "Godot Antigravity MCP: Terrain Connect", before_data, after_data)
			return {"status": 200, "data": {"ok": true, "connected": coords.size()}}

	return {"status": 400, "data": {"ok": false, "error": "Unknown tilemap action: %s" % action}}


static func _record_tilemap_undo(
	plugin: EditorPlugin,
	root: Node,
	layer: TileMapLayer,
	label: String,
	before_data: PackedByteArray,
	after_data: PackedByteArray
) -> void:
	var ur := plugin.get_undo_redo()
	ur.create_action(label, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_property(layer, "tile_map_data", after_data)
	ur.add_undo_property(layer, "tile_map_data", before_data)
	ur.commit_action(false)
	EditorInterface.mark_scene_as_unsaved()


static func handle_gridmap(plugin: EditorPlugin, payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var node_path := String(payload.get("node_path", "")).strip_edges()
	var node := SceneHandler.find_node(root, node_path)
	if not (node is GridMap):
		return {"status": 404, "data": {"ok": false, "error": "GridMap not found at: %s" % node_path}}

	var gm := node as GridMap
	var action := String(payload.get("action", "info")).strip_edges().to_lower()
	match action:
		"info":
			var items: Array[Dictionary] = []
			if gm.mesh_library != null:
				for item_id in gm.mesh_library.get_item_list():
					items.append({"id": item_id, "name": gm.mesh_library.get_item_name(item_id)})
			return {
				"status": 200,
				"data": {
					"ok": true,
					"node_path": node_path,
					"used_cell_count": gm.get_used_cells().size(),
					"cell_size": {"x": gm.cell_size.x, "y": gm.cell_size.y, "z": gm.cell_size.z},
					"mesh_library": gm.mesh_library.resource_path if gm.mesh_library != null else "",
					"items": items,
				},
			}
		"get_cells":
			var limit := clampi(int(payload.get("limit", 500)), 1, 5000)
			var out: Array[Dictionary] = []
			for c in gm.get_used_cells():
				if out.size() >= limit:
					break
				out.append({
					"x": c.x, "y": c.y, "z": c.z,
					"item": gm.get_cell_item(c),
					"orientation": gm.get_cell_item_orientation(c),
				})
			return {"status": 200, "data": {"ok": true, "count": out.size(), "cells": out}}
		"set_cells":
			var cells_raw: Variant = payload.get("cells", [])
			if not (cells_raw is Array) or (cells_raw as Array).is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing non-empty 'cells' array"}}
			var ur := plugin.get_undo_redo()
			ur.create_action("Godot Antigravity MCP: Edit GridMap", UndoRedo.MERGE_DISABLE, root)
			for c in (cells_raw as Array):
				if c is Dictionary:
					var d := c as Dictionary
					var pos := Vector3i(int(d.get("x", 0)), int(d.get("y", 0)), int(d.get("z", 0)))
					var item_id := int(d.get("item", 0))
					var orient := int(d.get("orientation", 0))
					var old_item := gm.get_cell_item(pos)
					var old_orient := gm.get_cell_item_orientation(pos)
					ur.add_do_method(gm, "set_cell_item", pos, item_id, orient)
					ur.add_undo_method(gm, "set_cell_item", pos, old_item, old_orient)
			ur.commit_action()
			EditorInterface.mark_scene_as_unsaved()
			return {"status": 200, "data": {"ok": true, "updated": (cells_raw as Array).size()}}
		"clear":
			var ur := plugin.get_undo_redo()
			ur.create_action("Godot Antigravity MCP: Clear GridMap", UndoRedo.MERGE_DISABLE, root)
			for c in gm.get_used_cells():
				ur.add_undo_method(gm, "set_cell_item", c, gm.get_cell_item(c), gm.get_cell_item_orientation(c))
			ur.add_do_method(gm, "clear")
			ur.commit_action()
			EditorInterface.mark_scene_as_unsaved()
			return {"status": 200, "data": {"ok": true, "cleared": true}}

	return {"status": 400, "data": {"ok": false, "error": "Unknown gridmap action: %s" % action}}
