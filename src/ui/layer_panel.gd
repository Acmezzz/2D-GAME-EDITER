extends RefCounted
## 层下拉和层管理。画布负责图层数据，面板负责控件与交互。
const BasisFields := preload("res://src/ui/grid_basis_fields.gd")
const LayerStyle := preload("res://src/ui/layer_style_dialog.gd")
const Styles := preload("res://src/project/visual_styles.gd")
const TILE_GRID_PRESETS := [
	["沿用地图格", {}], ["独立正交", {"gridProjection": "orthogonal"}],
	["独立等距", {"gridProjection": "isometric"}], ["独立六边", {"gridProjection": "hexagonal"}],
	["独立三角", {"gridProjection": "orthogonal", "gridTopology": "triangles"}]]

var app
var _layer_btn: Button
var _manage_btn: Button
var _layer_menu: PopupPanel
var _layer_menu_body: VBoxContainer
var _layer_mgr: PopupPanel
var _layer_mgr_rows: VBoxContainer

func _init(host) -> void:
	app = host

func build_picker() -> HBoxContainer:
	var row: HBoxContainer = app.UiKitScript.hbox(4)
	_layer_btn = app.UiKitScript.button("层：—", _toggle_layer_menu, "plain")
	_layer_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_layer_btn.clip_text = true
	_layer_btn.custom_minimum_size.x = 120
	_layer_btn.tooltip_text = "选择当前绘制的图层"
	_layer_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_layer_btn)
	_manage_btn = app.UiKitScript.button("管理", _open_layer_manager, "ghost")
	_manage_btn.tooltip_text = "新建、改名或排序图层，也可设置游戏开始时是否显示。"
	row.add_child(_manage_btn)
	_layer_menu = PopupPanel.new()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_layer_menu_body = app.UiKitScript.vbox(2)
	_layer_menu_body.custom_minimum_size.x = 246
	scroll.add_child(_layer_menu_body)
	_layer_menu.add_child(scroll)
	app.add_child(_layer_menu)
	return row

func set_disabled(disabled: bool) -> void:
	_layer_btn.disabled = disabled
	_manage_btn.disabled = disabled

## 层下拉 + 内联显隐/锁定。当前层用 ACCENT 底标出；
## 按钮文字同步成当前层名，这样「现在画哪一层」在左栏一眼可见，不用展开菜单。
func refresh() -> void:
	if _layer_btn == null:
		return
	_layer_btn.text = "层：%s  ▾" % app._layer_label(app.canvas.active_layer) if app.map_loaded else "尚未打开地图"
	if _layer_menu.visible:
		_refresh_menu_rows()

func _refresh_menu_rows() -> void:
	for c in _layer_menu_body.get_children():
		_layer_menu_body.remove_child(c)
		c.queue_free()
	# 层数 = 地图 meta.layers 层栈 + 碰撞元层（下拉最后，名字走 app._layer_label）
	for i in app.canvas.layer_count() + 1:
		var lname: String = app._layer_label(i)
		var is_cur: bool = i == app.canvas.active_layer
		var row = app.UiKitScript.hbox(2)
		var sel_btn = app.UiKitScript.button(lname, func():
			_layer_menu.hide()
			app._editor_state_ctrl.apply("", i), "ghost")
		sel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sel_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sel_btn.clip_text = true
		sel_btn.custom_minimum_size.x = 100
		sel_btn.tooltip_text = lname
		sel_btn.add_theme_font_size_override("font_size", app.UiThemeScript.FS_SMALL)
		if is_cur:
			var sb = app.UiThemeScript.box(app.UiThemeScript.ACCENT_BG,
				app.UiThemeScript.ACCENT, app.UiThemeScript.R_INNER, 4, 4)
			sel_btn.add_theme_stylebox_override("normal", sb)
			sel_btn.add_theme_color_override("font_color", app.UiThemeScript.TEXT)
		row.add_child(sel_btn)
		var shown: bool = app.canvas.is_layer_visible(i)
		var locked: bool = app.canvas.is_layer_locked(i)
		var vis_btn = app.UiKitScript.button("显示" if shown else "隐藏", func():
			app.canvas.set_layer_hidden(i, app.canvas.is_layer_visible(i))
			refresh(), "toggle")
		vis_btn.button_pressed = shown
		vis_btn.tooltip_text = "点击隐藏此层（仅编辑器）" if shown else "点击显示此层（仅编辑器）"
		row.add_child(vis_btn)
		var lock_btn = app.UiKitScript.button("锁定" if locked else "可编辑", func():
			app.canvas.set_layer_locked(i, not app.canvas.is_layer_locked(i))
			refresh(), "toggle")
		lock_btn.button_pressed = locked
		lock_btn.custom_minimum_size.x = 68
		lock_btn.tooltip_text = "点击解锁此层" if locked else "点击锁定此层"
		row.add_child(lock_btn)
		_layer_menu_body.add_child(row)
	# E3：滚动容器按行数给最小高度（ScrollContainer 自带最小高度是 0，弹窗会塌）。
	# 超过 420px 才滚动，长列表因此有可达路径（U05）。
	var mscroll := _layer_menu_body.get_parent() as ScrollContainer
	if mscroll != null:
		mscroll.custom_minimum_size.y = minf(_layer_menu_body.get_combined_minimum_size().y + 4.0, 420.0)

## 展开层下拉：定位在按钮正下方
func _toggle_layer_menu() -> void:
	if _layer_menu == null:
		return
	if _layer_menu.visible:
		_layer_menu.hide()
		return
	_refresh_menu_rows()
	var at: Vector2 = _layer_btn.get_screen_position()
	_layer_menu.reset_size()
	_layer_menu.popup(Rect2i(Vector2i(at) + Vector2i(0, int(_layer_btn.size.y)), _layer_menu.size))

## 层管理弹窗：每层一行（改名 / 运行时可见 / ↑↓ / 删除），底部新建层。
## 行操作走画布 layer_* API；meta.layers 同步更新，弹窗内容直接读它重填
## （画布 load_data 重建是异步的，不阻塞弹窗刷新）。碰撞元层不是栈层，不进列表。
func _open_layer_manager() -> void:
	var shell: Dictionary = app._popup_body("图层管理",
		"按 Enter 确认图层名称和数值；用箭头调整顺序。记得保存地图。")
	var pop: PopupPanel = shell.pop
	var body: VBoxContainer = shell.body
	_layer_mgr = pop
	# E3：层多时要有滚动路径（U05）——列表最高 360px，超出滚动，输入行与关闭钮常驻
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_layer_mgr_rows = app.UiKitScript.vbox(2)
	_layer_mgr_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_layer_mgr_rows)
	var row = app.UiKitScript.hbox(6)
	var input := LineEdit.new()
	input.placeholder_text = "新层名"
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(input)
	var create := func():
		await app.canvas.layer_add(input.text)
		if is_instance_valid(input):
			input.clear()
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui()
	input.text_submitted.connect(func(_text: String): create.call())
	row.add_child(app.UiKitScript.button("新建层", create, "primary"))
	body.add_child(row)
	var close_btn: Button = app.UiKitScript.button("关闭", pop.hide, "plain")
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	body.add_child(close_btn)
	_rebuild_layer_mgr()
	app._open_popup(pop)

## 重填层管理列表：读 meta.layers（layers_decl）直接重建，不依赖画布异步重建完成
func _rebuild_layer_mgr() -> void:
	if _layer_mgr == null or not is_instance_valid(_layer_mgr):
		return
	if _layer_mgr_rows == null or not is_instance_valid(_layer_mgr_rows):
		return
	for c in _layer_mgr_rows.get_children():
		_layer_mgr_rows.remove_child(c)
		c.queue_free()
	var decl: Array = app.canvas.layers_decl()
	var scroll := _layer_mgr_rows.get_parent() as ScrollContainer
	if scroll != null:
		scroll.custom_minimum_size.y = clampf(decl.size() * 88.0, 88.0, 360.0)
	if decl.is_empty():
		_layer_mgr_rows.add_child(app.UiKitScript.hint_label(
			"还没有图层——下方输入名字后点「新建层」。", app.POPUP_BODY_W))
		return
	for i in decl.size():
		_layer_mgr_rows.add_child(_layer_mgr_row(i, decl[i] as Dictionary))
		_layer_mgr_rows.add_child(_layer_mgr_params(i, decl[i] as Dictionary))

## 层码 → 当前下标（不可用返回 -1）。
## 行内回调不能捕获建行时的下标：每次层操作都全量重建并 await，期间层序/V 可能变了，
## 按下标写回会落到别的层上（V4 P1）。所有行操作都先按稳定层码重新定位。
func _idx_of_lid(lid: String) -> int:
	if lid == "":
		return -1
	var d: Array = app.canvas.layers_decl()
	for i in d.size():
		if d[i] is Dictionary and str((d[i] as Dictionary).get("id", "")) == lid:
			return i
	return -1

## 一层一行：名字（行内改名，回车提交）+ 运行时可见 + ↑ ↓ 删除
func _layer_mgr_row(i: int, decl: Dictionary) -> Control:
	var row = app.UiKitScript.hbox(4)
	var lid := str(decl.get("id", ""))
	var nm := LineEdit.new()
	nm.text = str(decl.get("name", ""))
	nm.placeholder_text = lid
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.tooltip_text = "层名（改成新名字后回车提交）"
	nm.text_submitted.connect(func(s: String):
		var at := _idx_of_lid(lid)
		if at < 0:
			app._set_status(" 该层已不存在：改名忽略")
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_rename(at, s)
		app._editor_state_ctrl.sync_ui())
	row.add_child(nm)
	var vis := CheckBox.new()
	vis.button_pressed = bool(decl.get("visible", true))
	vis.text = "开局显示"
	vis.tooltip_text = "游戏开始时显示此层。这与编辑器中的显示开关各自独立。"
	vis.toggled.connect(func(on: bool):
		var at := _idx_of_lid(lid)
		if at < 0:
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_set_visible(at, on)
		app._editor_state_ctrl.sync_ui())
	row.add_child(vis)
	var blend_opt := OptionButton.new()
	blend_opt.add_item("正常")
	blend_opt.set_item_metadata(0, "mix")
	blend_opt.add_item("加法")
	blend_opt.set_item_metadata(1, "add")
	blend_opt.add_item("相乘")
	blend_opt.set_item_metadata(2, "mul")
	blend_opt.select({"mix": 0, "add": 1, "mul": 2}.get(str(decl.get("blend", "mix")), 0))
	blend_opt.tooltip_text = "设置颜色怎样与下方图层叠加：正常、加法（如发光）或相乘（如阴影）。"
	blend_opt.item_selected.connect(func(idx: int):
		var at := _idx_of_lid(lid)
		if at < 0:
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_set_blend(at, str(blend_opt.get_item_metadata(idx))))
	row.add_child(blend_opt)
	var tile_grid := OptionButton.new()
	tile_grid.name = "LayerTileGrid_" + lid
	tile_grid.allow_reselect = true
	tile_grid.tooltip_text = "只更改这一层瓦片使用的网格，碰撞、出生点和实体位置不变。已有瓦片时，请用「复制到新网格」。"
	var configured: Dictionary = decl.get("tileGrid", {}) if decl.get("tileGrid") is Dictionary else {}
	var chosen := -1
	for preset in TILE_GRID_PRESETS:
		var slot := tile_grid.item_count
		tile_grid.add_item(preset[0])
		tile_grid.set_item_metadata(slot, preset[1])
		if configured == preset[1]:
			chosen = slot
	tile_grid.add_item("自定义瓦片网格…")
	var custom_at := tile_grid.item_count - 1
	if chosen < 0:
		chosen = custom_at
	tile_grid.select(chosen)
	tile_grid.disabled = app.canvas.layer_has_tiles(i)
	tile_grid.item_selected.connect(func(idx: int):
		if idx == custom_at:
			_layer_mgr.hide()
			_open_custom_grid(lid, configured)
			return
		var at := _idx_of_lid(lid)
		if at >= 0:
			var result: String = await app.canvas._layer_ops_ctrl.layer_set_tile_grid(at, tile_grid.get_item_metadata(idx))
			if result != "":
				app._set_status(result)
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui())
	row.add_child(tile_grid)
	var migrate_button = app.UiKitScript.button("复制到新网格…", func():
		_layer_mgr.hide()
		_open_grid_conversion(lid, configured), "ghost")
	migrate_button.name = "ConvertTileGrid_" + lid
	migrate_button.disabled = not app.canvas.layer_has_tiles(i)
	migrate_button.tooltip_text = "预览瓦片落点并复制到新层；保留源层。"
	row.add_child(migrate_button)
	var up = app.UiKitScript.button("↑", func():
		var at := _idx_of_lid(lid)
		if at > 0:
			app.canvas.layer_move(at, -1)
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui(), "ghost")
	up.disabled = i == 0
	up.tooltip_text = "上移一层"
	row.add_child(up)
	var down = app.UiKitScript.button("↓", func():
		var at := _idx_of_lid(lid)
		if at >= 0 and at < app.canvas.layer_count() - 1:
			app.canvas.layer_move(at, 1)
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui(), "ghost")
	down.disabled = i >= app.canvas.layer_count() - 1
	down.tooltip_text = "下移一层"
	row.add_child(down)
	var del = app.UiKitScript.button("删除", func(): await _delete_layer(lid), "ghost")
	del.tooltip_text = "删除该层及其瓦片、实体；绑定的格图空间会解绑并保留静态位置"
	row.add_child(del)
	return row

func _delete_layer(lid: String) -> void:
	if app.canvas.layer_count() <= 1:
		app._set_status("至少保留一个图层")
		return
	var at := _idx_of_lid(lid)
	if at < 0:
		return
	var editor = app.project_shell.content_editor
	if not editor.commit_fields():
		return
	var current: Callable = app._map_file_ctrl.document_guard()
	_layer_mgr.hide()
	if not await app._confirm_action("删除图层", "删除「%s」及其瓦片和实例。可用 Ctrl+Z 撤销。" % app.canvas.layer_name(at), "删除图层"):
		return
	if not current.call():
		app._set_status("地图已更改，请重新选择要删除的图层。")
		return
	await app.canvas.layer_del(at)
	_rebuild_layer_mgr()
	app._editor_state_ctrl.sync_ui()

func _open_grid_conversion(lid: String, initial: Dictionary) -> void:
	var cvs = app.canvas
	var source: Dictionary = cvs.map_data
	var at := _idx_of_lid(lid)
	if at < 0:
		return
	var shell: Dictionary = app._popup_body("复制瓦片到新网格",
		"在原图层上方新建一层，复制瓦片和显示设置。原图层及其中的实例、碰撞和连接保持原样。")
	var pop: PopupPanel = shell.pop
	var body: VBoxContainer = shell.body
	var kit = app.UiKitScript
	var title := LineEdit.new()
	title.name = "ConvertedLayerName"
	title.text = cvs.layer_name(at) + "（转换）"
	body.add_child(kit.field_row("新层名", title))
	var grids := OptionButton.new()
	grids.name = "LayerConversionGrid"
	for preset in TILE_GRID_PRESETS:
		grids.add_item(preset[0])
		grids.set_item_metadata(grids.item_count - 1, preset[1])
	grids.add_item("自定义斜四边格")
	grids.add_item("自定义斜三角格")
	grids.select(1)
	body.add_child(kit.field_row("新网格", grids))
	var custom := VBoxContainer.new()
	body.add_child(custom)
	var parsed := GridSpace.parse_basis(initial)
	var basis := BasisFields.add_to(custom, "LayerConversion", cvs.grid.tile,
		initial.get("gridBasis", []) if parsed.ok else [])
	basis.enabled.button_pressed = true
	basis.enabled.hide()
	custom.hide()
	var by_center := CheckBox.new()
	by_center.name = "LayerConversionByCenter"
	by_center.text = "按瓦片原来的位置找新格子"
	by_center.button_pressed = true
	body.add_child(by_center)
	body.add_child(kit.hint_label("取消勾选就保留格子编号。如果有瓦片越界，或有多块瓦片落在同一格，不会创建新图层。", 420))
	var status: Label = kit.hint_label("", 420)
	body.add_child(status)
	var frozen := {"plan": {}}
	var publish: Button = kit.button("预览新图层", Callable(), "primary")
	body.add_child(publish)
	var reset := func():
		frozen.plan = {}
		publish.text = "预览新图层"
		status.text = ""
	title.text_changed.connect(func(_s: String): reset.call())
	grids.item_selected.connect(func(i: int):
		custom.visible = i >= TILE_GRID_PRESETS.size()
		reset.call())
	by_center.toggled.connect(func(_enabled: bool): reset.call())
	for field: LineEdit in basis.axes:
		field.text_changed.connect(func(_s: String): reset.call())
	publish.pressed.connect(func():
		if app.canvas != cvs or not is_same(cvs.map_data, source):
			status.text = "地图已切换，请重新打开图层设置。"
			return
		if frozen.plan.has("snapshot"):
			publish.disabled = true
			if await cvs._layer_ops_ctrl.apply_tile_layer_copy(frozen.plan):
				if is_instance_valid(pop):
					pop.hide()
				app._editor_state_ctrl.sync_ui()
				app._set_status("已创建新图层。按 Ctrl+S 保存，或用 Ctrl+Z 撤销。")
			elif is_instance_valid(publish):
				reset.call()
				publish.disabled = false
				status.text = "地图已有改动，请重新检查。"
			return
		var spec: Dictionary
		if grids.selected < TILE_GRID_PRESETS.size():
			spec = grids.get_selected_metadata().duplicate(true)
		else:
			var read := BasisFields.read(basis)
			if not read.ok:
				status.text = read.error
				read.field.grab_focus()
				return
			spec = {"gridProjection": "orthogonal", "gridBasis": read.value}
			if grids.selected == TILE_GRID_PRESETS.size() + 1:
				spec["gridTopology"] = "triangles"
		var plan: Dictionary = cvs._layer_ops_ctrl.prepare_tile_layer_copy(lid, title.text.strip_edges(), spec,
			by_center.button_pressed)
		if plan.has("error"):
			status.text = plan.error
		elif not plan.has("snapshot"):
			status.text = "无法应用：越界 %d，重叠 %d。\n%s" % [plan.outside, plan.collisions, "\n".join(plan.examples)]
		else:
			status.text = "新层将写入 %d 格，其中 %d 格的格号改变。源层保持原样。" % [plan.count, plan.moved]
			frozen.plan = plan
			publish.text = "创建新图层"
		pop.size = pop.get_contents_minimum_size().ceil().min(Vector2i(app.get_viewport_rect().size) - Vector2i(40, 40)))
	app._open_popup(pop)

func _open_custom_grid(lid: String, initial: Dictionary) -> void:
	var cvs = app.canvas
	var source: Dictionary = cvs.map_data
	var shell: Dictionary = app._popup_body("自定义图层网格", "用像素设置网格沿两个方向的移动距离。支持四边格和三角格。")
	var pop: PopupPanel = shell.pop
	var body: VBoxContainer = shell.body
	var kit = app.UiKitScript
	var topology := OptionButton.new()
	topology.name = "LayerCustomTopology"
	topology.add_item("四边格")
	topology.add_item("三角格")
	topology.select(1 if initial.get("gridTopology") == "triangles" else 0)
	body.add_child(kit.field_row("格子形状", topology))
	var parsed := GridSpace.parse_basis(initial)
	var basis := BasisFields.add_to(body, "LayerCustom", cvs.grid.tile,
		initial.get("gridBasis", []) if parsed.ok else [])
	basis.enabled.button_pressed = true
	basis.enabled.hide()
	var status: Label = kit.hint_label("", 380)
	body.add_child(status)
	body.add_child(kit.button("应用网格设置", func():
		var at := _idx_of_lid(lid)
		if at < 0 or app.canvas != cvs or not is_same(cvs.map_data, source):
			status.text = "地图或图层已经改变，请重新打开设置。"
			return
		var read := BasisFields.read(basis)
		if not read.ok:
			status.text = read.error
			read.field.grab_focus()
			return
		var spec := {"gridProjection": "orthogonal", "gridBasis": read.value}
		if topology.selected == 1:
			spec["gridTopology"] = "triangles"
		var error: String = await cvs._layer_ops_ctrl.layer_set_tile_grid(at, spec)
		if error != "":
			if is_instance_valid(status):
				status.text = error
			return
		if is_instance_valid(pop):
			pop.hide()
		app._editor_state_ctrl.sync_ui(), "primary"))
	app._open_popup(pop)

## 数字字段（回车提交；非法输入回填当前值）
func _num_field(label: String, init: float, tip: String, cb: Callable) -> Control:
	var f := LineEdit.new()
	f.text = str(init)
	f.tooltip_text = tip
	f.custom_minimum_size.x = 56
	f.text_submitted.connect(func(s: String):
		if s.is_valid_float() and is_finite(float(s)):
			cb.call(float(s))
		else:
			f.text = str(init))
	var field = app.UiKitScript.vbox(2)
	field.add_child(app.UiKitScript.text_label(label, app.UiThemeScript.TEXT_DIM, app.UiThemeScript.FS_META))
	field.add_child(f)
	return field

## 当前层的偏移分量（提交时现读，避免闭包里留过期快照）
func _cur_off(i: int, comp: int) -> float:
	var d: Array = app.canvas.layers_decl()
	if i < 0 or i >= d.size():
		return 0.0
	var o = (d[i] as Dictionary).get("offset", null)
	if o is Array and (o as Array).size() >= 2:
		return float((o as Array)[comp])
	return 0.0

## 参数行（R-04 控件批）：y排序开关 + 视差/偏移/缩放数字字段，改动走 layer_set_param 重建。
## 同 _layer_mgr_row：回调按层码重新定位，不信任建行时的下标（V4 P1）。
func _layer_mgr_params(i: int, decl: Dictionary) -> Control:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	var lid := str(decl.get("id", ""))
	var ys := CheckBox.new()
	ys.text = "按上下位置排序"
	ys.button_pressed = bool(decl.get("ySort", false))
	var custom_tiles: bool = app.canvas.uses_custom_tile_view(i)
	ys.tooltip_text = ("这一层使用自定义网格，只有参与自动排序的实体会按 Y 坐标互相遮挡。瓦片请用前后图层控制遮挡。"
		if custom_tiles else "在本层按 Y 坐标排序瓦片和参与自动排序的实体。例如，人物向下走到树前时会挡住树。")
	ys.toggled.connect(func(on: bool):
		var at := _idx_of_lid(lid)
		if at < 0:
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_set_param(at, "ySort", on)
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui())
	row.add_child(ys)
	if custom_tiles:
		var hint := Label.new()
		hint.text = "仅实例"
		hint.tooltip_text = ys.tooltip_text
		row.add_child(hint)
	row.add_child(_num_field("视差速度", float(decl.get("parallax", 1.0)), "视差：镜头移动时，1 是正常速度，0.5 是半速，0 是固定，负数是反向。按 Enter 确认。", func(v: float):
		var at := _idx_of_lid(lid)
		if at < 0:
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_set_param(at, "parallax", v)
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui()))
	row.add_child(_num_field("横向偏移", _cur_off(i, 0), "横向移动整层（像素）。按 Enter 确认。", func(v: float):
		var at := _idx_of_lid(lid)
		if at < 0:
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_set_param(at, "offset", Vector2(v, _cur_off(at, 1)))
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui()))
	row.add_child(_num_field("纵向偏移", _cur_off(i, 1), "纵向移动整层（像素）。按 Enter 确认。", func(v: float):
		var at := _idx_of_lid(lid)
		if at < 0:
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_set_param(at, "offset", Vector2(_cur_off(at, 0), v))
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui()))
	row.add_child(_num_field("缩放倍数", float(decl.get("scale", 1.0)), "1 是原大小，0.5 是一半，2 是两倍。按 Enter 确认。", func(v: float):
		if v <= 0.0:
			app._set_status(" 层缩放必须大于 0（当前输入 %g 未应用）" % v)
			_rebuild_layer_mgr()
			return
		var at := _idx_of_lid(lid)
		if at < 0:
			_rebuild_layer_mgr()
			return
		await app.canvas.layer_set_param(at, "scale", v)
		_rebuild_layer_mgr()
		app._editor_state_ctrl.sync_ui()))
	if not Styles.styles(app.manifest).is_empty() or decl.has(Styles.LAYER_KEY):
		var style = app.UiKitScript.button("视觉样式…", func():
			_layer_mgr.hide()
			LayerStyle.open(app, lid), "ghost")
		style.name = "LayerVisualStyle_" + lid
		style.tooltip_text = str(decl.get("visualStyle", {}).get("id", "由游戏按原样渲染"))
		row.add_child(style)
	return row
