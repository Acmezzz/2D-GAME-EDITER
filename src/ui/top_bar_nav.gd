extends HBoxContainer
## 工作区导航：切图菜单、当前地图名、关卡 / 内容 / 资产切换。

const Kit := preload("res://src/ui/ui_kit.gd")
const CellGraphEditor := preload("res://src/ui/cell_graph_editor.gd")
const WorldEditor := preload("res://src/ui/world_layout_editor.gd")
const EventLayers := preload("res://src/project/event_layers.gd")
const EventLayerDialog := preload("res://src/ui/event_layers_dialog.gd")
const DraftReview := preload("res://src/ui/mcp_draft_review.gd")

var app

var _switch_btn: Button
var _switch_menu: PopupMenu
var _mode_btns := {}
var _mode_names := [["map", "地图"], ["content", "内容"], ["asset", "资产"]]
const QUICK_MAP_LIMIT := 8

func _init(host) -> void:
	app = host
	add_theme_constant_override("separation", 6)

func build() -> void:
	_switch_btn = Kit.button("打开地图 ▾", Callable(), "plain")
	_switch_btn.tooltip_text = "打开、切换地图（Ctrl+O 浏览项目地图）"
	_switch_btn.custom_minimum_size = Vector2(144, 0)
	_switch_btn.clip_text = true
	_switch_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(_switch_btn)
	_switch_menu = PopupMenu.new()
	_switch_menu.id_pressed.connect(_on_map_selected)
	_switch_btn.pressed.connect(func():
		_refresh_map_menu()
		var at := Vector2i(_switch_btn.get_screen_position()) + Vector2i(0, int(_switch_btn.size.y))
		_switch_menu.popup(Rect2i(at, Vector2i.ZERO)))
	add_child(_switch_menu)

	add_child(Kit.vdivider())
	for spec in _mode_names:
		var mode := str(spec[0])
		var btn: Button = Kit.button(str(spec[1]), _on_mode.bind(mode), "toggle")
		btn.tooltip_text = {"map": "地图：画场景、摆放角色和物件（Esc 返回）",
			"content": "内容：设置已摆放实体的功能和参数",
			"asset": "资产：查看素材、设置实体类型的自带功能"}.get(mode, "")
		_mode_btns[mode] = btn
		add_child(btn)

func set_mode(mode: String) -> void:
	for k in _mode_btns.keys():
		var b := _mode_btns[k] as Button
		if b != null:
			b.set_pressed_no_signal(str(k) == mode)

func refresh_map_label() -> void:
	var map_name: String = app.cur_map_name if app.map_loaded else ""
	var unsaved: bool = app.map_loaded and app.canvas.modified_flag
	_switch_btn.text = "▾  " + ("打开地图" if map_name == "" else ("• " if unsaved else "") + map_name)
	_switch_btn.tooltip_text = ("当前地图：" + map_name + ("（未保存）" if unsaved else "") + "\n" if map_name != "" else "") + \
		"切换地图及地图工具（Ctrl+O 浏览项目地图）"

func _on_mode(mode: String) -> void:
	if _mode_btns[mode].button_pressed == false:
		set_mode(mode)
		return
	var current := str(app.project_shell._view) if app._in_project_view() else "map"
	app._set_mode(mode)
	if (str(app.project_shell._view) if app._in_project_view() else "map") == current:
		set_mode(current)

## 菜单按弹出时的地图码绑定，图名用于显示和打开还没有地图码的文件。
var _menu_binds: Array = []

func _refresh_map_menu() -> void:
	_switch_menu.clear()
	_menu_binds.clear()
	var names: Array = app.MapStore.list_maps(app.manifest)
	_switch_menu.add_item("浏览项目地图…", _MENU_MAP_BROWSER)
	_switch_menu.add_separator()
	if not names.is_empty():
		var codes: Dictionary = app.MapStore.name_to_code(app.manifest)
		var drawings := EventLayers.drawing_codes(app.manifest)
		var prefs: Dictionary = app._prefs.get("authoring:" + app.cur_project_dir, {})
		var recent: Array = prefs.get("maps", [])
		var pinned: Array = prefs.get("pinned", [])
		var quick: Array = names
		if names.size() > QUICK_MAP_LIMIT:
			quick = []
			for nm in [app.cur_map_name] + names.filter(func(nm): return codes.get(nm, "") in pinned) + recent:
				if nm in names and nm not in quick:
					quick.append(nm)
					if quick.size() == QUICK_MAP_LIMIT:
						break
		for nm in quick:
			var code := str(codes.get(nm, ""))
			var caption := ("★ " if code in pinned else "") + str(nm)
			_switch_menu.add_item(caption + (" · 图组画布" if code in drawings else ""), _menu_binds.size())
			_menu_binds.append({"name": nm, "code": code})
			if nm == app.cur_map_name:
				var index := _switch_menu.item_count - 1
				_switch_menu.set_item_as_checkable(index, true)
				_switch_menu.set_item_checked(index, true)
	if app.map_loaded and app.cur_map_name not in names:
		_switch_menu.add_check_item("%s（未保存）" % app.cur_map_name)
		var working := _switch_menu.item_count - 1
		_switch_menu.set_item_checked(working, true)
		_switch_menu.set_item_disabled(working, true)
	elif names.is_empty():
		_switch_menu.add_item("（还没有地图）")
		_switch_menu.set_item_disabled(_switch_menu.item_count - 1, true)
	_switch_menu.add_separator()
	_switch_menu.add_item("编辑格图…", _MENU_CELL_GRAPH)
	_switch_menu.set_item_disabled(_switch_menu.item_count - 1, not app.map_loaded)
	_switch_menu.add_item("世界布局…", _MENU_WORLD)
	_switch_menu.add_item("图组…", _MENU_EVENTS)
	if app.map_loaded and not app.manifest.get(EventLayers.KEY, {}).is_empty():
		_switch_menu.add_check_item("显示叠加的画面与碰撞（只读）", _MENU_DRAWING_CONTEXT)
		_switch_menu.set_item_checked(_switch_menu.item_count - 1, app.canvas.show_event_context)
		if app.canvas.cur_map_code() in EventLayers.drawing_codes(app.manifest):
			_switch_menu.add_item("选择一张地图预览图组叠加效果…", _MENU_GROUP_PREVIEW)
	# 草稿恢复入口（A3）：只列真正有草稿的地图码，避免菜单变成大杂烩
	_switch_menu.add_separator()
	_switch_menu.add_item("刷新地图文件", _MENU_REFRESH_MAPS)
	_switch_menu.add_item("核对草稿…", _MENU_MCP_DRAFTS)
	var draft_keys: Array = preload("res://src/map/recovery.gd").list_drafts(app.manifest)
	if not draft_keys.is_empty():
		_switch_menu.add_item("恢复草稿…", _MENU_DRAFTS)

const _MENU_DRAFTS := 100000
const _MENU_CELL_GRAPH := 100001
const _MENU_WORLD := 100002
const _MENU_EVENTS := 100003
const _MENU_DRAWING_CONTEXT := 100004
const _MENU_REFRESH_MAPS := 100005
const _MENU_MCP_DRAFTS := 100006
const _MENU_MAP_BROWSER := 100007
const _MENU_GROUP_PREVIEW := 100008

func open_map_browser() -> void:
	var shell: Dictionary = app._popup_body("项目地图", "选择地图继续制作；常用地图可固定到地图菜单。")
	var pop: PopupPanel = shell.pop
	var body: VBoxContainer = shell.body
	var scopes := HFlowContainer.new()
	body.add_child(scopes)
	var search := LineEdit.new()
	search.placeholder_text = "地图名称或 ID"
	search.clear_button_enabled = true
	body.add_child(search)
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(480, 310)
	body.add_child(list)
	var hint := Kit.hint_label("", 440)
	body.add_child(hint)
	var names: Array = app.MapStore.list_maps(app.manifest)
	var codes: Dictionary = app.MapStore.name_to_code(app.manifest)
	var drawings := EventLayers.drawing_codes(app.manifest)
	var current: String = app.canvas.cur_map_code() if app.map_loaded else ""
	var related: Array = []
	if current != "":
		for ref in preload("res://src/map/map_flow.gd").references(app.manifest, app.canvas.map_data):
			if ref.value is Dictionary and ref.value.has("map"):
				related.append(ref.value.map)
		for row in app.manifest.get(EventLayers.KEY, {}).values():
			if current in row.get("maps", []):
				related.append_array(row.maps)
				related.append(row.get("drawingMap", ""))
	var key: String = "authoring:" + app.cur_project_dir
	var prefs: Dictionary = app._prefs.get_or_add(key, {})
	var recent: Array = prefs.get("maps", [])
	var pinned: Array = prefs.get_or_add("pinned", [])
	var state := {"scope": 0}
	var selected := func() -> Dictionary:
		var indices := list.get_selected_items()
		return list.get_item_metadata(indices[0]) if not indices.is_empty() else {}
	var pin := Kit.button("固定到地图菜单", Callable(), "ghost")
	var materials := Kit.button("使用所选地图的素材…", Callable(), "ghost")
	var footer := Kit.popup_buttons(Callable(), pop.hide, "打开地图")
	var open_btn := footer.get_child(-1) as Button
	var sync_selection := func():
		var row: Dictionary = selected.call()
		pin.disabled = row.get("code", "") == ""
		pin.text = "取消固定" if row.get("code", "") in pinned else "固定到地图菜单"
		materials.disabled = row.is_empty() or not app.map_loaded
		materials.tooltip_text = "先打开要摆放素材的那张地图。" if not app.map_loaded else \
			"在当前地图上使用所选地图用过的素材。"
		open_btn.disabled = row.is_empty()
	var all := names.duplicate()
	all.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)
	var refill := func(keep := ""):
		list.clear()
		var ordered := recent if state.scope == 1 else all
		var q := search.text.strip_edges().to_lower()
		for name_ in ordered:
			if name_ not in names:
				continue
			var code: String = codes.get(name_, "")
			if (state.scope == 2 and code not in related) or (state.scope == 3 and code not in pinned):
				continue
			var caption: String = ("★ " if code in pinned else "") + str(name_)
			if code in drawings:
				caption += " · 图组画布"
			if code != "" and code == current:
				caption += " · 当前"
			if q != "" and q not in caption.to_lower():
				if q not in code.to_lower():
					continue
			var i := list.add_item(caption)
			list.set_item_tooltip(i, "%s · %s" % [name_, code] if code != "" else str(name_))
			list.set_item_metadata(i, {"name": name_, "code": code})
			if name_ == keep or (keep == "" and code != "" and code == current):
				list.select(i)
		if list.item_count > 0 and list.get_selected_items().is_empty():
			list.select(0)
		list.ensure_current_is_visible.call_deferred()
		hint.text = "%d / %d 张地图" % [list.item_count, names.size()]
		if list.item_count == 0:
			hint.text = "还没有保存的地图。可从文件菜单新建地图。" if names.is_empty() else \
				"这个范围没有匹配的地图。可选「全部地图」或清空搜索。"
		sync_selection.call()
	var open := func():
		var row: Dictionary = selected.call()
		if row.is_empty():
			return
		pop.hide()
		if app.map_loaded and row.name == app.cur_map_name:
			return
		if row.code in drawings:
			await app._map_file_ctrl.open_event_drawing(row.code)
		elif row.code != "":
			await app._map_file_ctrl.open_map_by_code(row.code)
		else:
			await app._map_file_ctrl.open_map_by_name(row.name)
		_refresh_active_view()
	var actions := Kit.hbox(6)
	actions.add_child(pin)
	pin.pressed.connect(func():
		var row: Dictionary = selected.call()
		if row.get("code", "") == "":
			return
		if row.code in pinned:
			pinned.erase(row.code)
		else:
			pinned.append(row.code)
		app._save_prefs()
		refill.call(row.name))
	actions.add_child(materials)
	materials.pressed.connect(func():
		var row: Dictionary = selected.call()
		if not row.is_empty():
			pop.hide()
			app._set_mode("map")
			if not app._in_project_view():
				app._palette_ctrl.open_browser(app.MapStore.read(app.manifest, row.name), row.name))
	body.add_child(actions)
	body.add_child(footer)
	open_btn.pressed.connect(open)
	var group := ButtonGroup.new()
	for i in 4:
		var tab := Kit.button(["全部地图", "近期打开", "相关地图", "已固定"][i], func():
			state.scope = i
			refill.call(), "toggle")
		tab.button_group = group
		tab.set_pressed_no_signal(i == 0)
		tab.disabled = i == 2 and current == ""
		scopes.add_child(tab)
	search.text_changed.connect(func(_q: String): refill.call())
	search.text_submitted.connect(func(_q: String): open.call())
	list.item_activated.connect(func(_i: int): open.call())
	list.item_selected.connect(func(_i: int): sync_selection.call())
	refill.call()
	app._open_popup(pop)
	search.grab_focus()

## 草稿列表弹窗：每份草稿给「恢复 / 打开已保存的地图 / 丢弃」三个选择。
func _open_draft_picker() -> void:
	var rec := preload("res://src/map/recovery.gd")
	var keys: Array = rec.list_drafts(app.manifest)
	if keys.is_empty():
		app._set_status("没有可恢复的草稿")
		return
	var shell: Dictionary = app._popup_body("恢复草稿", "打开草稿会替换画布上的内容。按 Ctrl+S 才会保存到原地图。")
	var pop: PopupPanel = shell.pop
	var body: VBoxContainer = shell.body
	for k in keys:
		# 草稿文件名 = 草稿键（有地图码用码、否则图名）。按文件名直接读，
		# 不能拿空码 + 图名去重算路径——带码地图会算出另一种键，读不到自己的草稿（A3）。
		var key := str(k)
		var d: Dictionary = rec.read_draft_key(app.manifest, key)
		var row: HBoxContainer = app.UiKitScript.hbox(6)
		var label: Label = app.UiKitScript.text_label("%s  ·  %s" % [str(d.get("mapName", key)), key], app.UiThemeScript.TEXT, app.UiThemeScript.FS_SMALL)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		row.add_child(app.UiKitScript.button("恢复", func():
			pop.hide()
			draft_pick(key, "restore"), "primary"))
		row.add_child(app.UiKitScript.button("打开已保存的地图", func():
			pop.hide()
			draft_pick(key, "open"), "ghost"))
		row.add_child(app.UiKitScript.button("丢弃", func():
			pop.hide()
			draft_pick(key, "discard"), "ghost"))
		body.add_child(row)
	app._open_popup(pop)

## 由弹窗按钮调用的实际动作入口（地图控制器负责载入/丢弃）。
## 参数是**草稿键**（文件名），不是图名：地图改名后图名会变，键仍指向同一份草稿。
func draft_pick(draft_key: String, action: String) -> void:
	if app._map_file_ctrl == null:
		return
	match action:
		"restore":
			await app._map_file_ctrl.restore_draft_key(draft_key)
		"open":
			await app._map_file_ctrl.open_draft_target(draft_key)
		"discard":
			var rec := preload("res://src/map/recovery.gd")
			rec.remove_draft_key(app.manifest, draft_key)
			app._set_status("已丢弃草稿：" + draft_key)
	_refresh_active_view()

func _on_map_selected(id: int) -> void:
	if id == _MENU_GROUP_PREVIEW:
		app._map_file_ctrl.choose_event_preview_base()
		return
	if id == _MENU_MCP_DRAFTS:
		await DraftReview.open(app)
		return
	if id == _MENU_REFRESH_MAPS:
		app.MapStore.invalidate_read_cache()
		if app.map_loaded:
			app._map_file_ctrl.refresh_event_drawings()
		app._set_status("已刷新地图列表")
		return
	if id == _MENU_DRAWING_CONTEXT:
		app.canvas.show_event_context = not app.canvas.show_event_context
		app._map_file_ctrl.refresh_event_drawings()
		app._layout_ctrl._refresh_view_toggles()
		return
	if id == _MENU_EVENTS:
		EventLayerDialog.open(app)
		return
	if id == _MENU_MAP_BROWSER:
		open_map_browser()
		return
	if id == _MENU_WORLD:
		WorldEditor.open(app)
		return
	if id == _MENU_CELL_GRAPH:
		CellGraphEditor.open(app)
		return
	if id == _MENU_DRAFTS:
		_open_draft_picker()
		return
	if id < 0 or id >= _menu_binds.size():
		return
	var selected: Dictionary = _menu_binds[id]
	if app.map_loaded and selected.name == app.cur_map_name:
		return
	var code: String = selected.code
	if code in EventLayers.drawing_codes(app.manifest):
		await app._map_file_ctrl.open_event_drawing(code)
		_refresh_active_view()
		return
	if code.is_empty():
		# An unissued legacy map is opened as a document before it receives its first code.
		await app._map_file_ctrl.open_map_by_name(selected.name)
	elif not await app._map_file_ctrl.open_map_by_code(code):
		return
	_refresh_active_view()


func _refresh_active_view() -> void:
	refresh_map_label()
	if app._in_project_view() and app.project_shell._view == "content":
		app.project_shell.content_editor.refresh_list()
