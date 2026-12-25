tool
extends ScrollContainer

var _selection
var plugin
var ticks_per_frame :float= 1

var last_selected_node_index :int= 0
var last_scene_root

func _ready() -> void:
	pass

func set_plugin(script):
	plugin = script
	_selection = plugin.get_editor_interface().get_selection()
	_selection.connect("selection_changed", self, "_on_selection_changed")
	
	$"%FrameStart".connect("pressed", self, "_on_set_frame_to_start_end_tick", ["start"])
	$"%FrameEnd".connect("pressed", self, "_on_set_frame_to_start_end_tick", ["end"])
	$"%FrameIASA".connect("pressed", self, "_on_set_frame_to_start_end_tick", ["iasa"])
	$"%FrameHitIASA".connect("pressed", self, "_on_set_frame_to_start_end_tick", ["iasa_hit"])
	
	$"%BWD".connect("pressed", self, "_on_frame_adv_down")
	$"%FWD".connect("pressed", self, "_on_frame_adv_up")
	$"%START".connect("pressed", self, "_on_frame_set_start")
	$"%END".connect("pressed", self, "_on_frame_set_end")
	
	$"%AnimSlider".connect("value_changed", self, "_on_frame_set_slider")
	
	$"%AnimSync".connect("toggled", self, "_on_sync_toggled")
	$"%AnimSprites".connect("item_selected", self, "_on_animsprite_selected")

##########################################################
func _on_frame_adv_up():
	_adv_spriteframe("fwd")
	
func _on_frame_adv_down():
	_adv_spriteframe("bwd")
	
func _on_frame_set_start():
	_adv_spriteframe("0")
	
func _on_frame_set_end():
	_adv_spriteframe("999999")
	
func _on_frame_set_slider(value):
	_adv_spriteframe(str(value))
	
func _on_set_frame_to_start_end_tick(action:String) -> void:
	var scene_root = plugin.get_editor_interface().get_edited_scene_root()
	if not scene_root: return
	
	var anim_sprite := _get_current_animsprite()
	if not anim_sprite or not anim_sprite.frames: return
	var anim_names := anim_sprite.frames.get_animation_names()
	
	var selected := _get_single_selected_node()

	var wanted_anim := _find_matching_name_from_hierarchy(selected, anim_names)
	var effective_anim := anim_sprite.animation
	if wanted_anim != "":
		effective_anim = wanted_anim
	if effective_anim == "": return

	var frame_count := anim_sprite.frames.get_frame_count(effective_anim)
	if frame_count <= 0: return

	var tick = 0
	var start_tick = 0
	var active_ticks = 0
	var current_node := selected
	if  _node_has_tick_fields(current_node):
		start_tick = int(current_node.get("start_tick"))
		active_ticks = int(current_node.get("active_ticks"))
		if active_ticks < 1: active_ticks = 1

		tick = start_tick
		if action == "end":
			tick = start_tick + (active_ticks - 1)
		
		current_node = selected.get_parent()
	
	if current_node is ObjectState:
		if action == "iasa":
			var iasa_tick := int(current_node.get("iasa_at"))
			tick = iasa_tick + 1
			
		if action == "iasa_hit":
			var iasa_tick := int(current_node.get("iasa_on_hit"))
			tick = iasa_tick + 1

	var desired_frame := _tick_to_frame_index_for_node(tick, current_node)
	desired_frame = Utils.int_clamp(desired_frame, 0, frame_count-1)

	_adv_spriteframe(str(desired_frame))
#	_apply_sync(null, false)

##########################################################

func _adv_spriteframe(action:String):
	
	var selected := _get_single_selected_node()
#	if not _node_has_tick_fields(selected):
#		return
	
	var scene_root = plugin.get_editor_interface().get_edited_scene_root()
	if not scene_root: return
	
	var anim_sprite := _get_current_animsprite()
	if not anim_sprite or not anim_sprite.frames:
		return

	var anim_names := anim_sprite.frames.get_animation_names()
	var wanted_anim := _find_matching_name_from_hierarchy(selected, anim_names)

	var effective_anim := anim_sprite.animation
	if wanted_anim != "":
		effective_anim = wanted_anim

	if effective_anim == "": return

	var frame_count := anim_sprite.frames.get_frame_count(effective_anim)
	if frame_count <= 0: return

	var adv = 0
	if action.is_valid_integer():
		adv = int(action)
	elif action == "fwd":
		adv = anim_sprite.frame+1
	elif action == "bwd":
		adv = anim_sprite.frame-1
	
	anim_sprite.frame = Utils.int_clamp(adv, 0, frame_count)
	set_frame(anim_sprite.frame)
	
#	only use it for selection, since it will bloat the editor with unnecessary undo actions otherwise
func _apply_sync(start_node:Node2D, use_end_tick = false) -> void:
	var scene_root = plugin.get_editor_interface().get_edited_scene_root()
	if not scene_root: return
	
	var anim_sprite := _get_current_animsprite()
	if not anim_sprite or not anim_sprite.frames: return
	var anim_names := anim_sprite.frames.get_animation_names()
		
	var wanted_anim := _find_matching_name_from_hierarchy(start_node, anim_names)
	var effective_anim := anim_sprite.animation

	if wanted_anim != "":
		effective_anim = wanted_anim
	if effective_anim == "": return
	
	var frame_count := anim_sprite.frames.get_frame_count(effective_anim)
	if frame_count <= 0: return
	
	var desired_frame := _hitbox_matching_frame(start_node)
	desired_frame = Utils.int_clamp(desired_frame, 0, frame_count-1)
	
	var will_change_anim := (wanted_anim != "" and anim_sprite.animation != wanted_anim)
	var will_change_frame := (anim_sprite.frame != desired_frame) and (start_node is Hitbox or start_node is HurtboxState or start_node is LimbHurtbox)
	if not will_change_anim and not will_change_frame:
		return
		
	if will_change_anim or will_change_frame:
		var undo = plugin.get_undo_redo()
		undo.create_action("Sync AnimatedSprite animation to state")

		undo.add_do_property(anim_sprite, "animation", wanted_anim)
		undo.add_undo_property(anim_sprite, "animation", anim_sprite.animation)

		undo.add_do_property(anim_sprite, "frame", desired_frame)
		undo.add_undo_property(anim_sprite, "frame", anim_sprite.frame)

		undo.commit_action()
















func _on_sync_toggled(on:bool):
	pass
		
func _on_animsprite_selected(index:int):
	var anim_sprite := _get_current_animsprite()
	if not anim_sprite or not anim_sprite.frames:
		return
	$"%AnimSlider".min_value = 0
	$"%AnimSlider".max_value = anim_sprite.frames.get_frame_count(anim_sprite.animation)-1

func _get_current_animsprite() -> AnimatedSprite:
	var scene_root = plugin.get_editor_interface().get_edited_scene_root()
	if $"%AnimSprites".get_selected_id() == 0:
		if not scene_root:
			return null
		return _dfs_find_first_animated_sprite(scene_root)
		
	else:
		var nodes := get_animsprites(scene_root)
		return nodes[$"%AnimSprites".get_selected_id()-1]
		
func _update_hitbox_panel_state() -> void:
	var node = _get_single_selected_node()
	var ok := _node_has_tick_fields(node)
	$"%FrameStart".disabled = not ok
	$"%FrameStart".text = "Set frame to start_tick"
	$"%FrameEnd".disabled = not ok
	$"%FrameEnd".text = "Set frame to end_tick"
	$"%FrameIASA".disabled = false
	$"%FrameIASA".text = "Set frame to iasa"
	$"%FrameHitIASA".disabled = false
	$"%FrameHitIASA".text = "Set frame to iasa on hit"
	
	var is_objstate = ((node.get("iasa_at") is int) and (node.get("iasa_on_hit") is int))
	var is_objstate_parent = ((node.get_parent().get("iasa_at") is int) and (node.get_parent().get("iasa_on_hit") is int))
	
	if is_objstate:
		if node.iasa_at <= -1:
			$"%FrameIASA".disabled = true
		else: $"%FrameIASA".text += str(" (",node.iasa_at+1,"f)")
		if node.iasa_on_hit <= -1:
			$"%FrameHitIASA".disabled = true
		else: $"%FrameHitIASA".text += str(" (",node.iasa_on_hit+1,"f)")
		
	elif ok:
		var start_tick = int(node.start_tick)
		var active_ticks = int(node.active_ticks)
		if active_ticks < 1: active_ticks = 1
		var end_tick = start_tick + (active_ticks - 1)
		$"%FrameStart".text += str(" (",start_tick,"f)")
		$"%FrameEnd".text += str(" (",end_tick,"f)")
		
		if is_objstate_parent:
			if node.get_parent().iasa_at <= -1:
				$"%FrameIASA".disabled = true
			else: $"%FrameIASA".text += str(" (",node.get_parent().iasa_at+1,"f)")
			if node.get_parent().iasa_on_hit <= -1:
				$"%FrameHitIASA".disabled = true
			else: $"%FrameHitIASA".text += str(" (",node.get_parent().iasa_on_hit+1,"f)")
		else:
			$"%FrameIASA".disabled = true
			$"%FrameHitIASA".disabled = true
			
	else:
		$"%FrameIASA".disabled = true
		$"%FrameHitIASA".disabled = true
			
	$"%FWD".disabled = false
	$"%BWD".disabled = false
	$"%START".disabled = false
	$"%END".disabled = false
	$"%AnimSync".disabled = false
	$"%AnimSprites".disabled = false
	$"%AnimSlider".editable = true
	
	var scene_root = plugin.get_editor_interface().get_edited_scene_root()
	if not scene_root:
		$"%AnimNumber".text = "   "
		return
		
	last_selected_node_index = $"%AnimSprites".get_selected_id()

	$"%AnimSprites".clear()
	$"%AnimSprites".add_item("Default")
	for i in get_animsprites(scene_root):
		if i is AnimatedSprite:
			var icon = plugin.get_editor_interface().get_base_control().get_icon("AnimatedSprite", "EditorIcons")
			$"%AnimSprites".add_icon_item(icon, i.name)
	if last_selected_node_index > $"%AnimSprites".get_item_count()-1:
		last_selected_node_index = $"%AnimSprites".get_item_count()-1
	if last_scene_root and scene_root == last_scene_root:
		$"%AnimSprites".select(last_selected_node_index)
		
	var anim_sprite := _get_current_animsprite()
	if not anim_sprite or not anim_sprite.frames:
		$"%AnimNumber".text = "   "
		$"%FWD".disabled = true
		$"%BWD".disabled = true
		$"%START".disabled = true
		$"%END".disabled = true
		$"%AnimSync".disabled = true
		$"%AnimSync".set_pressed_no_signal(false)
		$"%AnimSlider".editable = false
		return
	$"%AnimSlider".min_value = 0
	$"%AnimSlider".max_value = anim_sprite.frames.get_frame_count(anim_sprite.animation)-1
	set_frame(anim_sprite.frame)

func _on_selection_changed() -> void:
	_update_hitbox_panel_state()
	var scene_root = plugin.get_editor_interface().get_edited_scene_root()
	last_scene_root = scene_root	
	_sync_for_current_selection()

func _sync_for_current_selection() -> void:
	var nodes := []
	if _selection:
		nodes = _selection.get_selected_nodes()
	if nodes.empty():
		return
	var picked = nodes[0]
	if not $"%AnimSync".pressed:
		_apply_sync(picked)
	ticks_per_frame = _set_ticks_per_frame(picked)
	_update_hitbox_panel_state()

func _dfs_find_first_animated_sprite(n: Node) -> AnimatedSprite:
	if n is AnimatedSprite and n.name == "Sprite":
		return n as AnimatedSprite

	for c in n.get_children():
		if c is Node:
			var found := _dfs_find_first_animated_sprite(c)
			if found:
				return found
	return null

func get_animsprites(root: Node) -> Array:
	var result := []
	_collect_nodes(root, result)
	return result

func _collect_nodes(node: Node, result: Array) -> void:
	if node is AnimatedSprite:
		result.append(node)

	for child in node.get_children():
		_collect_nodes(child, result)
	
func _find_matching_name_from_hierarchy(node: Node, anim_names: PoolStringArray) -> String:
	var seen := {}
	var current := node
	while current:
		var candidate := String(current.name)
		if current is ObjectState and not current.sprite_animation.empty():
			candidate = String(current.sprite_animation)

		if not seen.has(candidate):
			seen[candidate] = true
			if _animation_exists(anim_names, candidate):
				return candidate

		current = current.get_parent()
	return ""

func _hitbox_matching_frame(node: Node) -> int:
	var current := node
	
	if current is Hitbox:
		return int(ceil(current.start_tick/ticks_per_frame)) - 1
		
	elif current is HurtboxState or current is LimbHurtbox:
		return int(ceil(current.start_tick/ticks_per_frame))
		
	return 0

func _set_ticks_per_frame(node: Node) -> int:
	var current := node
	var value = 1.0
	if current is ObjectState:
		value = current.ticks_per_frame
		value = max(value, 1.0)
	elif current.get_parent() is ObjectState:
		value = current.get_parent().ticks_per_frame
		value = max(value, 1.0)
	return value
	
func _get_single_selected_node() -> Node:
	if not _selection:
		return null
	var nodes = _selection.get_selected_nodes()
	if nodes.empty():
		return null
	return nodes[0]

func _animation_exists(anim_names: PoolStringArray, name: String) -> bool:
	for n in anim_names:
		if n == name:
			return true
	return false
	
func _node_has_tick_fields(n: Node) -> bool:
	if not n:
		return false
	# Works for custom Hitbox/CollisionBox scripts as long as they expose these properties.
	return ("start_tick" in n) and ("active_ticks" in n)

func _tick_to_frame_index_for_node(tick: int, n: Node) -> int:
	if _is_hitbox(n): 				return int(ceil(tick/ticks_per_frame)) - 1
	elif _is_collision_box(n): 		return int(ceil(tick/ticks_per_frame))
	else: 							return int(ceil(tick/ticks_per_frame)) - 1

func _is_hitbox(n: Node) -> bool:
	return n is Hitbox

func _is_collision_box(n: Node) -> bool:
	return (n is HurtboxState) or (n is LimbHurtbox)

func set_frame(frame:int):
	
	if ticks_per_frame > 1.0: 	$"%AnimNumber".text = str(" ", frame+1, " (", ((frame*ticks_per_frame)+1), "-", (frame*ticks_per_frame)+int(ticks_per_frame), ") ")
	else: 						$"%AnimNumber".text = str(" ", frame+1, " ")
	
	$"%AnimSlider".value = frame
