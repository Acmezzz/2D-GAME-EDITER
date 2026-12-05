extends RefCounted
## 实例编排画布和绑定操作；排版坐标与执行顺序独立。
## repeatable 声明允许从菜单添加同功能的独立绑定；继承行与附加行分开识别。

const Kit := preload("res://src/ui/ui_kit.gd")
const Th := preload("res://src/ui/ui_theme.gd")
const FunctionDecls := preload("res://src/content/function_decl.gd")
const Catalog := preload("res://src/content/authoring_catalog.gd")
const Assets := preload("res://src/assets/asset_decl.gd")
const NODE_SPACING := Vector2(274, 220)

class BindingCanvas extends GraphEdit:
	func _is_in_input_hotzone(_node: Object, _port: int, _at: Vector2) -> bool:
		return false

	func _is_in_output_hotzone(_node: Object, _port: int, _at: Vector2) -> bool:
		return false

# content_editor 持有该子控制器；反向只保留弱引用，切换项目时可释放。
var _host_ref: WeakRef
var host:
	get: return _host_ref.get_ref()
var app    # 根应用（= host.app）
var _render_generation := 0
var graph: GraphEdit
var _graph_instance: EntityNode
var _graph_offset := Vector2.ZERO
var _graph_zoom := 1.0
var _focus_added := false
var inline_fields: VBoxContainer
var inline_parameters: VBoxContainer
var _recent_functions: Array = []

func _init(h) -> void:
	_host_ref = weakref(h)
	app = h.app

## 同名转发属性（读写穿透到宿主，保住搬动文本零改动）
var manifest: Dictionary:
	get: return host.manifest
var _selected_fn: int:
	get: return host._selected_fn
	set(v): host._selected_fn = v

## 同名包装方法（真实实现经 host 转发）
## 这里所有调用点都是「改绑定前先冲刷控件值」，不能走完整 commit——
## 那会把 staged 新内容提前写盘（只有正式保存/试玩才该落盘，A2）。
func commit() -> bool:
	return host.commit_fields()
func _current_fns() -> Array:
	return host._current_fns()
func _current_spr() -> EntityNode:
	return host._current_spr()
func _write_fns(n: EntityNode, fns: Array) -> void:
	host._write_fns(n, fns)
func _refresh_all() -> void:
	host._refresh_all()
func _rebuild_right() -> void:
	host._rebuild_right()
func _mount_codes() -> Dictionary:
	return host._mount_codes()
func _open_lib(i: int) -> void:
	host._open_lib(i)

func build_graph() -> Control:
	_render_generation += 1
	inline_fields = null
	inline_parameters = null
	var box := Kit.vbox(8)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var spr := _current_spr()
	if spr == null:
		_graph_instance = null
		graph = null
		box.add_child(Kit.empty_state("◇", "选一个实例", "点击左侧列表里的实体，也可在「地图定位」里点选。"))
		return box
	var fns := _current_fns()
	var can_add := not _function_index().is_empty()
	var bar := HFlowContainer.new()
	box.add_child(bar)
	bar.add_child(Kit.section_label("功能编排"))
	var add := Kit.button("添加功能…", func(): _open_candidates(-1, _free_position(_graph_point(graph.size * 0.35))), "primary")
	add.disabled = not can_add
	if add.disabled:
		add.tooltip_text = "这个项目还没有可用功能。请让游戏开发者添加功能，再重新打开项目。"
	bar.add_child(add)
	if not fns.is_empty():
		bar.add_child(Kit.button("把功能用到其他实例…", _copy_bindings, "ghost"))
	box.add_child(Kit.hint_label("双击空白处添加功能。点节点编辑，按节点上的 ✕ 或选中后按 Delete 移除。执行顺序在右栏调整。", 240))

	if spr == _graph_instance and is_instance_valid(graph):
		_graph_offset = graph.scroll_offset
		_graph_zoom = graph.zoom
	else:
		_graph_offset = Vector2.ZERO
		_graph_zoom = 1.0
	_graph_instance = spr
	graph = BindingCanvas.new()
	graph.name = "BindingGraph"
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	graph.right_disconnects = false
	graph.show_arrange_button = false
	graph.add_theme_color_override("grid_minor", Th.BORDER.darkened(0.65))
	graph.add_theme_color_override("grid_major", Th.BORDER.darkened(0.35))
	graph.add_theme_stylebox_override("panel", Th.box(Th.BG_VOID, Th.BORDER, 0))
	box.add_child(graph)
	var view := graph
	view.popup_request.connect(func(at: Vector2):
		if can_add:
			_add_at_blank(at))
	view.gui_input.connect(func(event: InputEvent):
		if can_add and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
				and event.pressed and event.double_click:
			_add_at_blank(event.position))
	view.end_node_move.connect(func(): _save_positions(spr, view))
	view.delete_nodes_request.connect(func(nodes: Array[StringName]):
		var indices: Array[int] = []
		for node_name in nodes:
			var node := view.get_node_or_null(NodePath(node_name))
			if node != null:
				indices.append(int(node.get_meta("binding_index", -1)))
		_delete_functions(indices))
	var has_params := not (Assets.by_id(manifest, spr.asset).get("fields", []) as Array).is_empty()
	var occupied: Array[Rect2] = []
	var slot_size := NODE_SPACING - Vector2(18, 18)
	for row: Dictionary in fns:
		if row.has("editorPosition"):
			occupied.append(Rect2(_position(row, Vector2.ZERO), slot_size))
	if has_params:
		var at := Vector2(20, 36)
		if not spr.raw.has("editorPosition"):
			while occupied.any(func(rect: Rect2): return rect.intersects(Rect2(at, slot_size))):
				at.y += NODE_SPACING.y
		var params := _new_node("InstanceParametersNode", "实例参数", -1, spr.raw, at)
		occupied.append(Rect2(params.position_offset, slot_size))
		var entry := _node_card("编辑实例参数", _pick_instance_values, _selected_fn < 0)
		entry.name = "InstanceParametersButton"
		params.add_child(entry)
		if _selected_fn < 0:
			inline_parameters = Kit.vbox(4)
			params.add_child(inline_parameters)
		params.reset_size()

	var lanes := {}
	var ordered := range(fns.size())
	ordered.sort_custom(func(a: int, b: int):
		var first = fns[a].get("order", a + 1)
		var second = fns[b].get("order", b + 1)
		return a < b if first == second else first < second)
	for i in ordered:
		var row: Dictionary = fns[i]
		var timing := str(row.get("trigger", ""))
		var lane: Dictionary = lanes.get_or_add(timing, {
			"y": 36.0 + (lanes.size() + int(has_params)) * NODE_SPACING.y, "x": 20.0})
		var at := Vector2(lane.x, lane.y)
		if not row.has("editorPosition"):
			while occupied.any(func(rect: Rect2): return rect.intersects(Rect2(at, slot_size))):
				at.x += NODE_SPACING.x
			lane.x = at.x + NODE_SPACING.x
		var node := _build_fn_node(i, row, at, can_add)
		var serial: bool = row.get("enabled", true) and not row.get("parallel", false)
		if serial and lane.has("before"):
			var before: GraphNode = lane.before
			view.connect_node(before.name, 0, node.name, 0)
		if row.get("enabled", true):
			lane.erase("before")
			if serial:
				lane.before = node
	view.zoom = _graph_zoom
	view.set_deferred("scroll_offset", _graph_offset)
	if _focus_added:
		_focus_added = false
		_reveal_added.call_deferred(view, view.get_node_or_null("BindingNode%d" % (_selected_fn + 1)))
	return box

func _graph_point(local: Vector2) -> Vector2:
	return ((local + graph.scroll_offset) / graph.zoom).round()

func _add_at_blank(local: Vector2) -> void:
	var at := _graph_point(local)
	for node in graph.get_children():
		if node is GraphNode and Rect2(node.position_offset, node.size).has_point(at):
			return
	_open_candidates(-1, at)

func _free_position(at: Vector2) -> Vector2:
	var occupied: Array[Rect2] = []
	for node in graph.get_children():
		if node is GraphNode:
			occupied.append(Rect2(node.position_offset, node.size).grow(12.0))
	var rect := Rect2(at, Vector2(236, 182))
	while true:
		var hit := occupied.find_custom(func(other: Rect2): return rect.intersects(other))
		if hit == -1:
			return rect.position
		rect.position.x = occupied[hit].end.x + 16.0
	return at

func _reveal_added(view: GraphEdit, node: GraphNode) -> void:
	if view != graph or node == null:
		return
	var visible := Rect2(view.scroll_offset, view.size)
	var point := node.position_offset * view.zoom
	if not visible.has_point(point + Vector2(100, 75) * view.zoom):
		view.scroll_offset = point - view.size * Vector2(0.25, 0.2)

static func _position(row: Dictionary, fallback: Vector2) -> Vector2:
	var value = row.get("editorPosition")
	if value is Array and value.size() == 2 and (value[0] is float or value[0] is int) \
			and (value[1] is float or value[1] is int):
		var point := Vector2(value[0], value[1])
		if point.is_finite():
			return point
	return fallback

func _new_node(node_name: String, title: String, i: int, row: Dictionary, at: Vector2) -> GraphNode:
	var node := GraphNode.new()
	node.name = node_name
	node.title = title
	node.custom_minimum_size.x = 226
	node.position_offset = _position(row, at)
	node.set_meta("start", node.position_offset)
	node.set_meta("binding_index", i)
	node.get_titlebar_hbox().mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_stylebox_override("panel", Th.box(Th.BG_PANEL, Th.BORDER, 6, 10, 8, 1))
	node.add_theme_stylebox_override("panel_selected", Th.box(Th.BG_PANEL, Th.ACCENT, 6, 10, 8, 1))
	node.add_theme_stylebox_override("titlebar", Th.box(Th.BG_RAISED, Th.BORDER, 6, 10, 6, 1))
	node.add_theme_stylebox_override("titlebar_selected", Th.box(Th.BG_HOVER, Th.ACCENT, 6, 10, 6, 1))
	graph.add_child(node)
	return node

func _build_fn_node(i: int, row: Dictionary, at: Vector2, can_add: bool) -> GraphNode:
	var token := _fn_token(_current_fns(), i)
	var node := _new_node("BindingNode%d" % (i + 1), _timing_name(row), i, row, at)
	node.selected = i == _selected_fn
	var line := Kit.hbox(4)
	node.add_child(line)
	var entry := _node_card("", func(): _pick_fn(_fn_index_of(_current_fns(), token)), i == _selected_fn)
	entry.name = "BindingRow%d" % (i + 1)
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(entry)
	_set_card_caption(entry, i, row)
	var plus := Kit.button("＋", func():
		var current := _fn_index_of(_current_fns(), token)
		if current >= 0:
			_open_candidates(current, _free_position(node.position_offset + Vector2(node.size.x + 28, 0))), "ghost")
	plus.name = "InsertBinding"
	plus.tooltip_text = "在这项功能之后插入一项新功能"
	plus.disabled = not can_add
	line.add_child(plus)
	if _can_remove(_current_fns(), i):
		var remove := Kit.del_button(func(): _delete_fn(_fn_index_of(_current_fns(), token)),
			"从当前实例移除此功能。保留内容库里的内容。")
		remove.name = "RemoveBinding"
		line.add_child(remove)
	# 可见端口只给自动绘制的连线用；不接手工连接信号。
	node.set_slot(0, true, 0, Th.BORDER_HI, true, 0, Th.ACCENT_HI)
	if i == _selected_fn:
		inline_fields = Kit.vbox(4)
		node.add_child(inline_fields)
	node.reset_size()
	return node

func _save_positions(spr: EntityNode, view: GraphEdit) -> void:
	var moved := view.get_children().filter(func(child): return child is GraphNode \
		and child.position_offset != child.get_meta("start"))
	if moved.is_empty() or view != graph or spr != _current_spr():
		return
	var history: Dictionary = app.canvas._undo_history_ctrl.inst_rows([spr])
	if not history.get("ok", false):
		app.canvas.push_undo()
	for node in moved:
		var i: int = node.get_meta("binding_index")
		var data: Dictionary = spr.raw if i < 0 else spr.functions[i]
		data["editorPosition"] = [node.position_offset.x, node.position_offset.y]
		node.set_meta("start", node.position_offset)
	if history.get("ok", false):
		app.canvas._undo_history_ctrl.inst_commit(history.rows)
	app.canvas._mark_ents()

func build_actions() -> Control:
	var fns := _current_fns()
	var box := Kit.vbox(6)
	_add_selected_actions(box, fns[_selected_fn], _fn_token(fns, _selected_fn), fns.size())
	return box

func _timing_name(row: Dictionary) -> String:
	var code := str(row.get("trigger", ""))
	return "由游戏决定" if code.is_empty() else str(FunctionDecls.trigger_options(manifest, _resolve_fn(row).id).get(code, code))

func _node_card(label: String, choose: Callable, selected: bool) -> Button:
	var entry := Kit.button(label, choose, "toggle")
	entry.set_pressed_no_signal(selected)
	entry.clip_text = true
	entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
	entry.custom_minimum_size.y = 54
	return entry

func _pick_instance_values() -> void:
	if commit():
		_selected_fn = -1
		_rebuild_right()

func refresh_selected_card() -> void:
	var fns := _current_fns()
	if is_instance_valid(graph) and _selected_fn in range(fns.size()):
		var card := graph.find_child("BindingRow%d" % (_selected_fn + 1), true, false) as Button
		if card != null:
			_set_card_caption(card, _selected_fn, fns[_selected_fn])

func _set_card_caption(entry: Button, i: int, row: Dictionary) -> void:
	var id: String = _resolve_fn(row).id
	var label := FunctionDecls.function_name(manifest, id) if id != "" else str(row.get("fn", "未声明"))
	var title := str(row.get("name", ""))
	var content: String = row.get("content", "")
	if title == "" and id != "" and content != "":
		title = str(host.read_content_staged(id, content).get("name", ""))
	if title == "":
		title = content
	var name_ := title if title != "" else "尚未填写内容"
	var badges := PackedStringArray()
	if row.get("parallel", false):
		badges.append("并行")
	if not row.get("enabled", true):
		badges.append("停用")
	if _mount_state(_current_fns(), str(row.get("fn", ""))) == i:
		badges.append("资产自带")
	var text := "#%d  %s\n%s" % [i + 1, label, name_]
	if not badges.is_empty():
		text += "\n" + " · ".join(badges)
	entry.text = text
	entry.tooltip_text = text

func _add_selected_actions(box: VBoxContainer, row: Dictionary, tok: Dictionary, total: int) -> void:
	var i: int = tok.index
	var id: String = _resolve_fn(row).id
	var trg := OptionButton.new()
	trg.fit_to_longest_item = false
	trg.add_item("由游戏决定")
	trg.set_item_metadata(0, "")
	var current: String = row.get("trigger", "")
	var chosen := 0
	for option in _trigger_options(id):
		trg.add_item(option.t)
		trg.set_item_metadata(trg.item_count - 1, option.v)
		if option.v == current:
			chosen = trg.item_count - 1
	if current != "" and chosen == 0:
		trg.add_item("未声明：" + current)
		chosen = trg.item_count - 1
		trg.set_item_metadata(chosen, current)
	trg.select(chosen)
	trg.item_selected.connect(func(n: int): _set_trigger(tok, str(trg.get_item_metadata(n))))
	box.add_child(Kit.field_row("#%d 触发时机" % (i + 1), trg, 70))
	var settings := Kit.hbox(6)
	box.add_child(settings)
	var parallel := CheckBox.new()
	parallel.text = "并行"
	parallel.tooltip_text = "标记为与同一时机的其他功能并行；由游戏执行。"
	parallel.button_pressed = row.get("parallel", false)
	parallel.toggled.connect(func(v: bool): _set_parallel(tok, v))
	settings.add_child(parallel)
	var enabled := CheckBox.new()
	enabled.text = "启用"
	enabled.button_pressed = row.get("enabled", true)
	enabled.toggled.connect(func(v: bool): _set_enabled(tok, v))
	settings.add_child(enabled)
	if i > 0:
		var earlier := Kit.button("↑", func(): _move_token(tok, -1), "ghost")
		earlier.tooltip_text = "将此功能的执行顺序提前一位"
		settings.add_child(earlier)
	if i + 1 < total:
		var later := Kit.button("↓", func(): _move_token(tok, 1), "ghost")
		later.tooltip_text = "将此功能的执行顺序延后一位"
		settings.add_child(later)
	var commands := Kit.hbox(6)
	box.add_child(commands)
	commands.add_child(Kit.button("选择已有内容…", func():
		var at := _fn_index_of(_current_fns(), tok)
		if at >= 0:
			_open_lib(at), "ghost"))
	var mounted := _mount_state(_current_fns(), tok.code)
	if mounted == -2:
		var use_as_default := Kit.button("将此节点用作自带功能", func(): _choose_mount(tok), "ghost")
		use_as_default.tooltip_text = "此操作只影响当前实例。其他实例和资产设置不会改变。"
		commands.add_child(use_as_default)
	elif mounted != i:
		commands.add_child(Kit.del_button(func(): _delete_fn(_fn_index_of(_current_fns(), tok)), "从此实例移除功能；内容仍保存在内容库。"))

func _open_candidates(after: int, at_position: Vector2) -> void:
	if not commit():
		return
	var fns := _current_fns()
	var token := _fn_token(fns, after) if after >= 0 else {}
	var spr := _current_spr()
	var trigger := str(fns[after].get("trigger", "")) if after >= 0 else ""
	var snapshot: Dictionary = app.canvas.map_data
	var candidates := Catalog.functions(manifest, fns, snapshot, trigger, _recent_functions)
	var shell: Dictionary = app._popup_body("添加功能",
		"添加位置：%s。列表优先显示适合当前触发时机、在这张地图用过的功能。" % ("末尾" if after < 0 else "#%d 之后" % (after + 1)), true)
	var body: VBoxContainer = shell.body
	var popup: PopupPanel = shell.pop
	var filter := LineEdit.new()
	filter.placeholder_text = "功能名称、用途或 ID"
	filter.clear_button_enabled = true
	body.add_child(filter)
	var library_scope := OptionButton.new()
	for label in ["全部可添加功能", "本图已用", "最近添加"]:
		library_scope.add_item(label)
	body.add_child(library_scope)
	var scope := CheckBox.new()
	scope.text = "只看支持当前触发时机的功能"
	scope.disabled = trigger == ""
	scope.set_pressed_no_signal(trigger != "" and candidates.any(func(row): return row.compatible))
	scope.visible = trigger != ""
	body.add_child(scope)
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(500, 320)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(list)
	var info := Kit.hint_label("", 480)
	body.add_child(info)
	var footer := Kit.popup_buttons(Callable(), popup.hide, "添加到编排")
	var add := footer.get_child(-1) as Button
	var choose := func():
		var selected := list.get_selected_items()
		if selected.is_empty() or spr != _current_spr():
			return
		var at := _fn_index_of(_current_fns(), token) if not token.is_empty() else -1
		if not token.is_empty() and at < 0:
			return
		var item: Dictionary = list.get_item_metadata(selected[0])
		popup.hide()
		_add_fn(item.id, at, trigger if item.compatible else "", at_position)
	var populate := func():
		list.clear()
		var q := filter.text.strip_edges().to_lower()
		for item in candidates:
			if scope.button_pressed and not item.compatible:
				continue
			if (library_scope.selected == 1 and item.used == 0) or \
					(library_scope.selected == 2 and item.id not in _recent_functions):
				continue
			var summary := "%s · %s" % [item.name, item.reason]
			if q != "" and q not in ("%s %s %s" % [summary, item.id, item.description]).to_lower():
				continue
			var n := list.add_item(summary)
			list.set_item_tooltip(n, "%s\n%s" % [item.id, item.description])
			list.set_item_metadata(n, item)
		if list.item_count > 0:
			list.select(0)
		add.disabled = list.item_count == 0
		info.text = "%d / %d 个可添加功能" % [list.item_count, candidates.size()]
		if add.disabled:
			info.text = "当前筛选没有可添加的功能；可查看全部可添加功能或清空搜索。" if not candidates.is_empty() else \
				"没有其他功能可以添加。不能重复添加的功能已在这个实例上。"
	library_scope.item_selected.connect(func(_index: int): populate.call())
	scope.toggled.connect(func(_on: bool): populate.call())
	filter.text_changed.connect(func(_text: String): populate.call())
	filter.text_submitted.connect(func(_text: String): choose.call())
	list.item_activated.connect(func(_i: int): choose.call())
	body.add_child(footer)
	add.pressed.connect(choose)
	populate.call()
	app._open_popup(popup)
	filter.grab_focus()

func _copy_bindings() -> void:
	if not commit():
		return
	var from := _current_spr()
	var source := _current_fns().duplicate(true)
	var mounts := _mount_codes()
	var current: Callable = app._map_file_ctrl.document_guard(false)
	var shell: Dictionary = app._popup_body("把功能用到其他实例",
		"选择这张地图上的同类实例。添加功能后，这些实例共用原来的内容；编辑内容会影响所有使用它的实例。不可重复添加的功能会自动跳过。", true)
	var body: VBoxContainer = shell.body
	var pop: PopupPanel = shell.pop
	var list := ItemList.new()
	list.select_mode = ItemList.SELECT_MULTI
	list.custom_minimum_size = Vector2(460, 250)
	body.add_child(list)
	for item in host._entities():
		if item.node != from and item.asset == from.asset and not app.canvas.is_layer_code_locked(item.node.layer_id):
			var i := list.add_item("%s · %s · %s" % [item.name, item.code, str(Vector2i(item.position))])
			list.set_item_metadata(i, item.code)
	var notice := Kit.hint_label("已选 0 个目标。", 440)
	body.add_child(notice)
	list.multi_selected.connect(func(_i: int, _on: bool): notice.text = "已选 %d 个目标。" % list.get_selected_items().size())
	var apply := func():
		if not current.call():
			return
		var selected := list.get_selected_items()
		if selected.is_empty():
			return
		var nodes := []
		for i in selected:
			var node := host._find_ent(str(list.get_item_metadata(i))) as EntityNode
			if node == null or app.canvas.is_layer_code_locked(node.layer_id):
				notice.text = "选择里有不能编辑的实例。请检查它是否已删除，或所在图层是否锁定，再重新选择。"
				return
			nodes.append(node)
		var history: Dictionary = app.canvas._undo_history_ctrl.inst_rows(nodes)
		if not history.get("ok", false):
			app.canvas.push_undo()
		var count := 0
		for node in nodes:
			var rows: Array = node.functions.duplicate(true)
			var initial_size := rows.size()
			for original in source:
				var code: String = original.fn
				var fn_id := FunctionDecls.fn_id_of(manifest, code)
				if fn_id == "":
					continue
				if FunctionDecls.is_repeatable(manifest, fn_id):
					var mounted := FunctionDecls.mounted_index(rows, code) if mounts.has(code) else -1
					if mounted == -2:
						continue
					_identify_repeatable_rows(rows, code, mounted)
				elif rows.any(func(r): return r.fn == code):
					continue
				var row: Dictionary = original.duplicate(true)
				row.erase("mounted")
				row.erase("editorPosition")
				row.erase("editorGroup")
				row["bindingId"] = FunctionDecls.new_binding_id(rows)
				row["order"] = rows.size() + 1
				rows.append(row)
				count += 1
			if rows.size() != initial_size:
				node.functions = rows
		if count > 0:
			if history.get("ok", false):
				app.canvas._undo_history_ctrl.inst_commit(history.rows)
			app.canvas._mark_ents()
			_refresh_all()
		pop.hide()
		app._set_status("已添加 %d 项功能，并与原实例共用内容。" % count)
	body.add_child(Kit.popup_buttons(apply, pop.hide, "添加到所选实例"))
	app._open_popup(pop)

func _function_index() -> Dictionary:
	return FunctionDecls.functions(manifest)

## 解析一条绑定里的功能引用：磁盘上的 fn 一律是执行码，按码查 id；查不到 = 数据漂移。
## 返回 {id, code, known}——UI 全部按 id（人类名）组织，写盘只写 code。
func _resolve_fn(f: Dictionary) -> Dictionary:
	var code := str(f.get("fn", ""))
	var id := FunctionDecls.fn_id_of(manifest, code)
	return {"id": id, "code": code, "known": id != ""}

## 控件令牌仅在当前实例和右栏渲染中有效；有 ID 的行额外核对持久身份。
func _fn_token(fns: Array, i: int) -> Dictionary:
	var row: Dictionary = fns[i] if fns[i] is Dictionary else {}
	return {"code": str(row.get("fn", "")), "id": str(row.get("bindingId", "")),
		"index": i, "entity": _current_spr(), "generation": _render_generation}

func _fn_index_of(fns: Array, tok: Dictionary) -> int:
	if tok.get("generation") != _render_generation or tok.get("entity") != _current_spr():
		return -1
	var i := int(tok.get("index", -1))
	if i < 0 or i >= fns.size() or not fns[i] is Dictionary:
		return -1
	var row: Dictionary = fns[i]
	if str(row.get("fn", "")) != tok.code or str(row.get("bindingId", "")) != tok.id:
		return -1
	return i

func _mount_state(fns: Array, code: String) -> int:
	return FunctionDecls.mounted_index(fns, code) if _mount_codes().has(code) else -1

func _identify_repeatable_rows(fns: Array, code: String, mounted: int) -> void:
	if mounted >= 0:
		fns[mounted]["mounted"] = true
	for row in fns:
		if row.get("fn") == code and row.get("bindingId", "") == "":
			row["bindingId"] = FunctionDecls.new_binding_id(fns)

func _choose_mount(tok: Dictionary) -> void:
	if not commit():
		return
	var fns := _current_fns().duplicate(true)
	var i := _fn_index_of(fns, tok)
	if i < 0 or _mount_state(fns, tok.code) != -2:
		return
	var repeatable := FunctionDecls.is_repeatable(manifest, FunctionDecls.fn_id_of(manifest, tok.code))
	for j in fns.size():
		if not fns[j] is Dictionary or str(fns[j].get("fn", "")) != tok.code:
			continue
		fns[j].erase("mounted")
		if repeatable and str(fns[j].get("bindingId", "")) == "":
			fns[j]["bindingId"] = FunctionDecls.new_binding_id(fns)
	fns[i]["mounted"] = true
	_write_fns(_current_spr(), fns)
	_refresh_all()

func _pick_fn(i: int) -> void:
	if i < 0 or not commit():
		return
	_selected_fn = -1 if _selected_fn == i else i
	_rebuild_right()
	graph.grab_focus.call_deferred()

## 功能声明的 trigger id 白名单 → [{v: 时机码, t: 显示名}]。
## 声明按 id 引用时机池；绑定存码，UI 显示名。
func _trigger_options(fn_id: String) -> Array:
	var out: Array = []
	var choices := FunctionDecls.trigger_options(manifest, fn_id)
	for code in choices:
		out.append({"v": code, "t": choices[code]})
	return out

## 切换行设置前保存当前输入，重建时按绑定身份重新读取字段。
func _patch_setting(tok: Dictionary, key: String, value: Variant) -> void:
	if _fn_index_of(_current_fns(), tok) < 0 or not commit():
		return
	var fns := _current_fns().duplicate(true)
	var i := _fn_index_of(fns, tok)
	if i < 0 or fns[i].get(key) == value:
		return
	if value == null:
		fns[i].erase(key)
	else:
		fns[i][key] = value
	_write_fns(_current_spr(), fns)
	_rebuild_right()

func _set_parallel(tok: Dictionary, v: bool) -> void:
	_patch_setting(tok, "parallel", v)

func _set_trigger(tok: Dictionary, code: String) -> void:
	var trigger: Variant = code
	if code.is_empty():
		trigger = null
	_patch_setting(tok, "trigger", trigger)

func _set_enabled(tok: Dictionary, v: bool) -> void:
	var setting: Variant = null
	if not v:
		setting = false
	_patch_setting(tok, "enabled", setting)

func _delete_fn(i: int) -> void:
	_delete_functions([i])

func _can_remove(fns: Array, i: int) -> bool:
	return i >= 0 and i < fns.size() and not _mount_state(fns, str(fns[i].get("fn", ""))) in [i, -2]

func _delete_functions(indices: Array[int]) -> void:
	var spr := _current_spr()
	var fns := _current_fns()
	if spr == null:
		return
	var tokens := []
	for i in indices:
		if _can_remove(fns, i):
			tokens.append(_fn_token(fns, i))
	if tokens.is_empty() or not commit():
		return
	fns = _current_fns().duplicate(true)
	var removals: Array[int] = []
	for token: Dictionary in tokens:
		var index := _fn_index_of(fns, token)
		if _can_remove(fns, index) and not removals.has(index):
			removals.append(index)
	if removals.is_empty():
		return
	removals.sort()
	removals.reverse()
	for index: int in removals:
		fns.remove_at(index)
	# order 之后重排：序号是执行顺序的唯一真相，删除后不能留空洞
	FunctionDecls.renumber_bindings(fns)
	_selected_fn = -1
	_write_fns(spr, fns)
	_refresh_all()

func _move_token(tok: Dictionary, direction: int) -> void:
	_move_fn(_fn_index_of(_current_fns(), tok), direction)

## 绑定行 ↑/↓：交换相邻两条并重排 order（执行顺序 = 数组序）。
func _move_fn(i: int, dir: int) -> void:
	var spr := _current_spr()
	var fns := _current_fns()
	var j := i + dir
	if spr == null or i < 0 or i >= fns.size() or j < 0 or j >= fns.size():
		return
	var tok := _fn_token(fns, i)
	if not commit():
		return
	fns = _current_fns().duplicate(true)
	i = _fn_index_of(fns, tok)
	if i < 0:
		return
	j = i + dir
	if j < 0 or j >= fns.size():
		return
	var t = fns[i]
	fns[i] = fns[j]
	fns[j] = t
	FunctionDecls.renumber_bindings(fns)
	if _selected_fn == i:
		_selected_fn = j
	elif _selected_fn == j:
		_selected_fn = i
	_write_fns(spr, fns)
	_refresh_all()

## 追加功能：内容留空，等用户在表单里第一次改动时再生成 ID。
## 绑定里写执行码；码由 ensure_codes 在加载清单时补发，这里不可能缺。
func _add_fn(fn_id: String, after := -1, trigger := "", at: Variant = null) -> void:
	var spr := _current_spr()
	var code := FunctionDecls.fn_code(manifest, fn_id)
	if spr == null or code == "" or not commit() or spr != _current_spr():
		return
	var fns := _current_fns().duplicate(true)
	var repeatable := FunctionDecls.is_repeatable(manifest, fn_id)
	if not repeatable and fns.any(func(row): return row.get("fn") == code):
		return
	var mounted := _mount_state(fns, code)
	if mounted == -2:
		app._set_status("请先在现有节点中选择哪一项用作自带功能。")
		return
	var next := {"fn": code, "content": "", "name": "", "order": fns.size() + 1, "parallel": false}
	if repeatable:
		_identify_repeatable_rows(fns, code, mounted)
		next["bindingId"] = FunctionDecls.new_binding_id(fns)
	if trigger != "":
		next["trigger"] = trigger
	if at is Vector2:
		next["editorPosition"] = [at.x, at.y]
		_focus_added = true
	_selected_fn = fns.size() if after < 0 else after + 1
	fns.insert(_selected_fn, next)
	FunctionDecls.renumber_bindings(fns)
	_recent_functions.erase(fn_id)
	_recent_functions.push_front(fn_id)
	_recent_functions.resize(mini(12, _recent_functions.size()))
	_write_fns(spr, fns)
	_refresh_all()
