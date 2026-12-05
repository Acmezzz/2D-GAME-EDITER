extends RefCounted
## _layout_ctrl：从 src/app.gd 拆出的控制器。宿主状态经 app 引用。

const TopBarNavScript := preload("res://src/ui/top_bar_nav.gd")
const CollisionTypes := preload("res://src/assets/collision_types.gd")
const LayerPanel := preload("res://src/ui/layer_panel.gd")
const Popups := preload("res://src/ui/popups.gd")
const MapGamePreview := preload("res://src/ui/map_game_preview.gd")
const MapGeneratorDialog := preload("res://src/ui/map_generator_dialog.gd")
const MapFlowDialog := preload("res://src/ui/map_flow_dialog.gd")

var app   # 宿主引用
## 拆分出的子控制器
var _layer_ctrl   # layer_panel.gd：层下拉+层管理
var _popups_ctrl   # popups.gd：弹窗外壳/主题/速查
# 状态栏的常驻指示（与左侧消息分离，避免互相覆盖）
var _meta_tool: Label
var _meta_cursor: Label
var _dirty_badge: PanelContainer
var _nav_bar
var _work_actions: Dictionary
var _save_button: Button
var _map_actions := []
var _palette_buttons := {}
var _asset_palette: VBoxContainer
var _collision_palette: VBoxContainer
var _tile_back: Button
var _geometry_menu: MenuButton
# 画布视图开关（网格 / 框选）
var _grid_btn: Button
var _world_region_btn: Button
var _select_btn: Button
var _snap_btn: Button
var _fit_btn: Button
var _groups_btn: MenuButton
var _parallax_btn: Button
var _surface_inset: SpinBox
var _phase_choice: OptionButton
var _palette_hint: Label
var _browse_materials: Button
## 选中实体信息条（不做属性表单，只给类型名 / 内容状态 / 去内容编辑器）
var _sel_bar: PanelContainer
var _sel_name: Label
var _sel_state: Label
var _sel_eye: Button
func _init(host) -> void:
	app = host
	_layer_ctrl = LayerPanel.new(app)
	_popups_ctrl = Popups.new(self)
func _build_editor_ui() -> void:
	app._nav_bars.clear()  # 重建时丢弃旧顶栏导航条引用（控件已 queue_free）
	app._editor_state_ctrl = preload("res://src/canvas/editor_state.gd").new(app)
	for c in app.get_children():
		app.remove_child(c)
		c.queue_free()
	DisplayServer.window_set_title("%s — %s" % [ProjectSettings.get_setting("application/config/name"),
		app.manifest.get("projectName", "?")])
	var workspace := app.UiKitScript.vbox(0) as VBoxContainer
	workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app.add_child(workspace)
	workspace.add_child(_build_global_bar())
	var holder := PanelContainer.new()
	holder.add_theme_stylebox_override("panel", app.UiThemeScript.flat(app.UiThemeScript.BG_BASE, 0))
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	workspace.add_child(holder)
	var root := app.UiKitScript.vbox(0) as VBoxContainer
	holder.add_child(root)
	app._map_view = root

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 0)
	root.add_child(main)
	main.add_child(_build_palette_column())

	# 中列 = 画布本体。画布上方不再有横带，画布吃满剩余宽高。
	var mid_col := VBoxContainer.new()
	mid_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_col.add_theme_constant_override("separation", 0)
	main.add_child(mid_col)

	# 画布（SubViewport 包裹）——最深的底色，让内容跳出来
	var canvas_wrap := Control.new()
	canvas_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_wrap.custom_minimum_size = Vector2(240, 0)
	mid_col.add_child(canvas_wrap)

	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sv_bg = app.UiThemeScript.flat(app.UiThemeScript.BG_VOID, 0)
	svc.add_theme_stylebox_override("panel", sv_bg)
	canvas_wrap.add_child(svc)
	var sv := SubViewport.new()
	sv.handle_input_locally = false
	sv.size = Vector2i(100, 100)
	svc.add_child(sv)
	app.canvas = EditorCanvas.new()
	app.canvas.preview_parallax = false
	app.canvas.manifest = app.manifest
	# E2：引用字段写入口需要根 app（状态栏/确认框）——必须在挂树（_ready）之前注入
	app.canvas.app_host = app
	app.canvas.ent_sizes = app._entity_sizes()
	sv.add_child(app.canvas)

	# 没开地图时画布是全空的：铺一层引导，别让人对着一片空白猜
	var empty_actions: VBoxContainer = app.UiKitScript.vbox(16)
	empty_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	empty_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_actions.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var map_count: int = app.MapStore.list_maps(app.manifest).size()
	var empty: Control = app.UiKitScript.empty_state("", "%d 张项目地图" % map_count if map_count > 0 else "开始制作",
		"打开已有地图继续制作，或新建一张地图。" if map_count > 0 else
		"先新建一张地图。选瓦片画场景，选实体摆放角色或物件，再给它们添加功能。")
	empty.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	empty_actions.add_child(empty)
	var start: HBoxContainer = app.UiKitScript.hbox(8)
	start.alignment = BoxContainer.ALIGNMENT_CENTER
	start.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var can_continue := false
	if map_count > 0:
		var recent: Array = app._prefs.get("authoring:" + app.cur_project_dir, {}).get("maps", [])
		if not recent.is_empty() and recent[0] in app.MapStore.list_maps(app.manifest):
			can_continue = true
			start.add_child(app.UiKitScript.button("继续 " + str(recent[0]), func():
				await app._map_file_ctrl.open_map_by_name(recent[0]), "primary"))
		start.add_child(app.UiKitScript.button("打开项目地图…", func(): _nav_bar.open_map_browser(),
			"plain" if can_continue else "primary"))
	start.add_child(app.UiKitScript.button("新建地图…", func(): app._map_file_ctrl.on_new(),
		"primary" if map_count == 0 else "plain"))
	var content_actions: HBoxContainer = app.UiKitScript.hbox(8)
	content_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	content_actions.add_child(app.UiKitScript.button("项目内容库…", func():
		app._set_mode("content")
		app.project_shell.content_editor.open_project_library()))
	content_actions.add_child(app.UiKitScript.button("屏幕界面…", func():
		preload("res://src/ui/reference_view_library.gd").open(app, "", {"layout": true})))
	empty_actions.add_child(start)
	empty_actions.add_child(content_actions)
	var review: Button = app.UiKitScript.button("核对草稿…", func():
		await preload("res://src/ui/mcp_draft_review.gd").open(app), "ghost")
	review.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	empty_actions.add_child(review)
	app._canvas_empty = empty_actions
	app._canvas_empty.visible = false
	canvas_wrap.add_child(app._canvas_empty)

	# 选中实体信息条：浮在画布下沿，只给「类型 / 内容状态 / 去内容编辑器」。
	# 不做属性表单——参数属内容，归内容编辑器与资产目录。
	canvas_wrap.add_child(_build_sel_bar())
	# E1 临时选点确认条：选点模式期间浮在画布上沿，只有「确认 / 取消」两个出口
	canvas_wrap.add_child(_build_pick_bar())

	# E1 演出面板的画布停靠位：停靠形态下在画布下方占一条（控件原样搬过来，
	# 选中步骤/播放头跟手），返回内容页时再搬回三列下方。
	app._canvas_dock_slot = PanelContainer.new()
	app._canvas_dock_slot.custom_minimum_size = Vector2(0, 300)
	app._canvas_dock_slot.visible = false
	# 槽本身不画框（面板自带描边），只铺画布底色
	app._canvas_dock_slot.add_theme_stylebox_override("panel", app.UiThemeScript.flat(app.UiThemeScript.BG_BASE, 0))
	mid_col.add_child(app._canvas_dock_slot)

	root.add_child(_build_status_bar())

	app.canvas.cursor_info.connect(_on_cursor)
	app.canvas.action_hint.connect(app._set_status)
	app.canvas.modified.connect(_on_modified)
	app.canvas.entity_selected.connect(app._on_entity_selected)
	# E1 临时选点：画布点中候选 → 刷新确认条；确认按钮才提交
	app.canvas.pick_mode_picked.connect(app._on_pick_candidate)
	app.canvas.pick_mode_cancelled.connect(app._on_pick_cancelled)
	_pick_ok.pressed.connect(func(): app._end_canvas_pick(true))
	# 吸管：画布请求切工具/层，交由编辑状态控制器处理
	app.canvas.tool_requested.connect(app._editor_state_ctrl.apply)
	app._fill_palettes()
	app._editor_state_ctrl.apply("paint", 0)  # 初始：地形层 + 涂刷，按钮高亮由 sync_ui 统一刷新
	app._set_map_loaded(false)  # 防呆：没开地图前禁用全部编辑交互
	_build_project_view(holder)
	app._sync_panel_buttons("map")
	_set_status("点击「新建地图」开始制作，或打开一张已有地图继续。")


## 工作区共用同一条工具栏，切换页面时地图和导航入口保持原位。
func _build_global_bar() -> PanelContainer:
	var panel: PanelContainer = app.UiKitScript.frame(SIDE_BOTTOM, 14, 8)
	var bar: HBoxContainer = app.UiKitScript.hbox(8)
	panel.add_child(bar)

	var project: Label = app.UiKitScript.clipped_label(
		str(app.manifest.get("projectName", "项目")), app.UiThemeScript.TEXT, app.UiThemeScript.FS_MD)
	project.custom_minimum_size.x = 152
	bar.add_child(project)
	bar.add_child(app.UiKitScript.vdivider())

	app._map_btn = app.UiKitScript.button("文件 ▾", Callable(), "ghost")
	app._map_btn.tooltip_text = "地图文件和工具：新建、打开、改名、复制、尺寸与项目切换"
	bar.add_child(app._map_btn)
	var map_menu := PopupMenu.new()
	map_menu.add_item("新建地图…", 1)
	map_menu.add_item("从游戏生成地图…", 15)
	map_menu.add_item("重新生成到新地图…", 16)
	map_menu.add_item("打开项目地图…", 21)
	map_menu.add_item("打开或导入地图文件…", 2)
	map_menu.add_separator("当前地图")
	map_menu.add_item("重命名地图…", 10)
	map_menu.add_item("复制整张地图…", 11)
	map_menu.add_item("复制地图并更换网格…", 13)
	map_menu.add_item("调整地图尺寸…", 5)
	map_menu.add_item("地图规则与跳转…", 24)
	map_menu.add_item("批量替换瓦片…", 6)
	map_menu.add_item("预览地图的游戏画面…", 14)
	map_menu.add_item("在游戏画面中设置出生点…", 22)
	map_menu.add_separator("选区工具")
	map_menu.add_item("复制跨层选区选项…", 18)
	map_menu.add_item("跨层搬动选项…", 19)
	map_menu.add_separator("项目")
	map_menu.add_item("切换项目…", 20)
	map_menu.id_pressed.connect(_on_map_menu_id)
	_map_actions = [5, 6, 10, 11, 13, 18, 19]
	app._map_btn.pressed.connect(func():
		var no_preview := not MapGamePreview.available(app)
		var on_map: bool = app._map_view.visible
		for id in _map_actions:
			map_menu.set_item_disabled(map_menu.get_item_index(id), not app.map_loaded)
		for id in [6, 18, 19]:
			map_menu.set_item_disabled(map_menu.get_item_index(id), not on_map or not app.map_loaded)
		map_menu.set_item_disabled(map_menu.get_item_index(14), no_preview)
		map_menu.set_item_disabled(map_menu.get_item_index(22), no_preview)
		map_menu.set_item_disabled(map_menu.get_item_index(15), not MapGeneratorDialog.available(app))
		map_menu.set_item_disabled(map_menu.get_item_index(16), not MapGeneratorDialog.can_regenerate(app))
		map_menu.set_item_disabled(map_menu.get_item_index(24), not MapFlowDialog.available(app))
		_popup_below(map_menu, app._map_btn))
	bar.add_child(map_menu)

	_nav_bar = TopBarNavScript.new(app)
	_nav_bar.build()
	app._nav_bars.append(_nav_bar)
	bar.add_child(_nav_bar)
	bar.add_child(app.UiKitScript.spacer())

	var cfg: Button = app.UiKitScript.button("试玩配置…", func(): app._playtest_ctrl.open_configuration(), "ghost")
	var play: Button = app.UiKitScript.button("试玩地图", func(): app._playtest_ctrl.on_play(), "primary")
	play.tooltip_text = "保存并试玩当前地图"
	var start: Button = app.UiKitScript.button("检查与试玩…",
		func(): app._playtest_ctrl.open_release_check(), "ghost")
	var project_play: Button = app.UiKitScript.button("试玩项目", func():
		app._playtest_ctrl.on_play(Vector2i(-1, -1), true), "ghost")
	for button in [cfg, play, start, project_play]:
		bar.add_child(button)
	_work_actions = {"config": cfg, "map_play": play, "startup": start, "project_play": project_play}
	_save_button = app.UiKitScript.button("保存", func():
		if app._in_project_view():
			app.project_shell.save_current()
		else:
			app._on_save(), "primary")
	bar.add_child(_save_button)
	return panel

func update_work_toolbar(mode: String) -> void:
	var on_map := mode == "map"
	_work_actions.config.visible = on_map
	_work_actions.config.disabled = not app.map_loaded
	_work_actions.map_play.visible = on_map
	_work_actions.map_play.disabled = not app.map_loaded
	_work_actions.startup.visible = true
	_work_actions.project_play.visible = not on_map and bool(app.manifest.get("playtest", {}).get("projectEntry", false))
	_save_button.tooltip_text = ("保存资产清单" if mode == "asset" else "保存地图和未保存的内容") + "（Ctrl+S）"
	_save_button.theme_type_variation = "Button" if on_map else "PrimaryButton"
	_save_button.disabled = on_map and not app.map_loaded
	_nav_bar.refresh_map_label()

## 地图菜单：新建 / 打开 / 保存 / 重命名 / 尺寸。
func _on_map_menu_id(id: int) -> void:
	match id:
		1:
			app._map_file_ctrl.on_new()
		2:
			app._map_file_ctrl.on_open()
		3:
			app._on_save()
		5:
			preload("res://src/ui/map_resize.gd").open(app)
		6:
			# E2：按区域选区批量替换瓦片（一笔撤销；冲突先列）
			app._open_tile_replace()
		10:
			# 顶栏名字输入框已删：改名只能从菜单进弹窗
			app._map_file_ctrl.on_rename()
		11:
			# 整图复制（C2）：先填新名，计划预览失败留在弹窗里
			app._map_file_ctrl.on_duplicate()
		13:
			# B1-2：另存副本并把实例/出生点换算到新投影（原图不动）
			app._map_file_ctrl.on_convert_projection()
		14:
			MapGamePreview.open(app)
		22:
			MapGamePreview.open_spawn(app)
		24:
			MapFlowDialog.open(app)
		18:
			_world_region_options(false)
		19:
			_world_region_options(true)
		15:
			MapGeneratorDialog.open(app)
		16:
			MapGeneratorDialog.open(app, true)
		20:
			app._switch_project()
		21:
			_nav_bar.open_map_browser()

func _world_region_options(moving: bool) -> void:
	var cvs: EditorCanvas = app.canvas
	if not app.map_loaded or (not cvs.world_region_mode and not moving):
		app._set_status("先打开「跨层搬动」模式。")
		return
	var tool = cvs._world_region_move
	if not moving and not tool.selection.has_area():
		app._set_status("先框选需要复制的区域。")
		return
	var shell: Dictionary = app._popup_body("跨层搬动选项" if moving else "复制跨层选区",
		"选择拖动选区时还要一起移动哪些内容。移动格图会保留格子原有的 ID 和连接。" if moving else
		"复制格图时只带上选区内部的连接。如果复制了出生点，粘贴时会替换目标地图的出生点。")
	var body: VBoxContainer = shell.body
	var graph := CheckBox.new()
	graph.text = "一起移动格图" if moving else "复制格图和内部连接"
	graph.button_pressed = tool.move_graph if moving else true
	body.add_child(graph)
	var spawn := CheckBox.new()
	spawn.text = "搬动框内出生点" if moving else "包括框内的出生点"
	spawn.button_pressed = moving and tool.move_spawn
	body.add_child(spawn)
	var edges := CheckBox.new()
	edges.text = "让实例仍指向移走的格边" if moving else "让副本指向新复制的格边"
	edges.button_pressed = moving and tool.move_edges
	edges.tooltip_text = "只有两侧格子的中心都在选区里，且移动或粘贴后仍相邻，引用才会更新。"
	body.add_child(edges)
	var pop: PopupPanel = shell.pop
	var apply := func():
		if moving:
			tool.move_graph = graph.button_pressed
			tool.move_spawn = spawn.button_pressed
			tool.move_edges = edges.button_pressed
			app._set_status("已更新跨层搬动选项。")
			pop.hide()
		elif tool.copy(graph.button_pressed, spawn.button_pressed, edges.button_pressed):
			pop.hide()
	body.add_child(app.UiKitScript.popup_buttons(apply, pop.hide, "应用搬动选项" if moving else "复制选区"))
	app._open_popup(pop)

## 在锚点控件正下方弹菜单（宽高交给引擎按内容测算）
func _popup_below(pm: PopupMenu, anchor: Control) -> void:
	var at := Vector2i(anchor.get_screen_position()) + Vector2i(0, int(anchor.size.y))
	pm.popup(Rect2i(at, Vector2i.ZERO))


## 左栏：层下拉 + 瓦片/实体两组列表（互斥显示）+ 碰撞类型/形状控件（grid 层）

func _build_palette_column() -> PanelContainer:
	var col: PanelContainer = app.UiKitScript.frame(SIDE_RIGHT, 12, 12)
	col.custom_minimum_size.x = 226
	var v: VBoxContainer = app.UiKitScript.vbox(10)
	col.add_child(v)
	v.add_child(app.UiKitScript.section_label("图层"))

	v.add_child(_layer_ctrl.build_picker())
	_asset_palette = app.UiKitScript.vbox(10)
	_asset_palette.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_asset_palette)

	var tools: HBoxContainer = app.UiKitScript.hbox(4)
	tools.add_child(app.UiKitScript.section_label("资产"))
	tools.add_child(app.UiKitScript.spacer())
	_geometry_menu = MenuButton.new()
	_geometry_menu.text = "几何 ▾"
	_geometry_menu.tooltip_text = "绘制多边形、路径或为闭合实体添加轮廓"
	_geometry_menu.theme_type_variation = "GhostButton"
	var geometry_popup := _geometry_menu.get_popup()
	geometry_popup.add_item("绘制轮廓或路径", 0)
	geometry_popup.add_item("给选中实体添加孔洞", 1)
	geometry_popup.add_item("给选中实体添加外轮廓", 2)
	var draw := func(id: int):
		match id:
			0: app.canvas._geometry_draw.start()
			1: app.canvas._geometry_draw.start_hole()
			2: app.canvas._geometry_draw.start_part()
	geometry_popup.id_pressed.connect(draw)
	tools.add_child(_geometry_menu)
	_asset_palette.add_child(tools)
	var asset_row: HBoxContainer = app.UiKitScript.hbox(4)
	for spec in [["tiles", "瓦片"], ["images", "图片"], ["entities", "实体"]]:
		var button: Button = app.UiKitScript.button(str(spec[1]), func(): set_asset_category(str(spec[0])), "toggle")
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_palette_buttons[spec[0]] = button
		asset_row.add_child(button)
	_asset_palette.add_child(asset_row)
	_browse_materials = app.UiKitScript.button("选择素材…", func(): app._palette_ctrl.open_browser(), "ghost")
	_asset_palette.add_child(_browse_materials)
	_palette_hint = app.UiKitScript.hint_label("", 190)
	_asset_palette.add_child(_palette_hint)
	_tile_back = app.UiKitScript.button("", func(): app._palette_ctrl.go_back(), "ghost")
	_tile_back.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_tile_back.hide()
	_asset_palette.add_child(_tile_back)

	app.tile_list = ItemList.new()
	app.tile_list.icon_mode = ItemList.ICON_MODE_TOP
	app.tile_list.fixed_icon_size = Vector2i(40, 40)
	# 左栏收到 200px 后 4 列 × 68px 会横向溢出（文字被省略成「一 岩块件…」）。
	# 3 列 × 56px 刚好吃满，图标尺寸不变。
	app.tile_list.max_columns = 3
	app.tile_list.same_column_width = true
	app.tile_list.allow_reselect = true
	app.tile_list.fixed_column_width = 56
	app.tile_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# 瓦片列表点击走调色板控制器路由（两级导航：类别 → 资产）
	app.tile_list.item_clicked.connect(func(i: int, at: Vector2, mb: int): app._palette_ctrl.on_tile_click(i, at, mb))
	app.tile_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_asset_palette.add_child(app.tile_list)

	app.ent_list = ItemList.new()
	# 实体名较长（如「羽毛（冲刺）」），单列横排图标+名称，保证完整可读
	app.ent_list.icon_mode = ItemList.ICON_MODE_LEFT
	app.ent_list.fixed_icon_size = Vector2i(36, 36)
	app.ent_list.max_columns = 1
	app.ent_list.allow_reselect = true
	app.ent_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	app.ent_list.item_clicked.connect(app._editor_state_ctrl.pick_object)
	app.ent_list.visible = false
	app.ent_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_asset_palette.add_child(app.ent_list)

	# 碰撞层：左栏没有可选资产（碰撞块是画上去的，不是挑出来的）。
	# 但碰撞**类型**必须可选——类型决定游戏里的物理行为，画之前就得定下来。
	_collision_palette = app.UiKitScript.vbox(8)
	_collision_palette.hide()
	v.add_child(_collision_palette)
	_collision_palette.add_child(app.UiKitScript.section_label("碰撞笔刷"))

	# 类型：清单 collisionTypes 声明（没声明用内置缺省池）；gameplay 语义归游戏侧
	var type_row: HBoxContainer = app.UiKitScript.hbox(8)
	type_row.add_child(app.UiKitScript.text_label("类型", app.UiThemeScript.TEXT_DIM, app.UiThemeScript.FS_SMALL))
	var type_opt := OptionButton.new()
	type_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	type_opt.fit_to_longest_item = false
	type_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var pool: Array = CollisionTypes.pool(app.manifest)
	for row in pool:
		var d: Dictionary = row
		var tid := str(d.get("id", ""))
		if tid == "":
			continue
		var nm := str(d.get("name", tid))
		type_opt.add_item(nm)
		type_opt.set_item_metadata(type_opt.item_count - 1, tid)
		type_opt.get_popup().set_item_tooltip(type_opt.item_count - 1, "%s（%s）" % [nm, tid])
	if type_opt.item_count > 0:
		type_opt.select(0)
		var default_type := str(type_opt.get_item_metadata(0))
		if app.canvas != null:
			app.canvas.collision_type = default_type
	type_opt.tooltip_text = "这一笔画下去的碰撞类型；类型和颜色由清单 collisionTypes 声明"
	type_opt.item_selected.connect(func(i: int):
		app.canvas.collision_type = str(type_opt.get_item_metadata(i))
		app._set_status("碰撞类型：%s" % str(type_opt.get_item_text(i)))
		_refresh_tool_meta())
	type_row.add_child(type_opt)
	_collision_palette.add_child(type_row)

	# 形状独立于类型，写在各个碰撞格上。
	var shape_row: HBoxContainer = app.UiKitScript.hbox(8)
	shape_row.add_child(app.UiKitScript.text_label("形状", app.UiThemeScript.TEXT_DIM, app.UiThemeScript.FS_SMALL))
	var shape_opt := OptionButton.new()
	shape_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for spec in [["", "矩形（整格）"], ["r45", "斜坡 ◣（右高）"], ["l45", "斜坡 ◤（左高）"]]:
		shape_opt.add_item(str(spec[1]))
		shape_opt.set_item_metadata(shape_opt.item_count - 1, str(spec[0]))
	shape_opt.tooltip_text = "这一笔画下去的格子形状；斜坡画成三角"
	shape_opt.item_selected.connect(func(i: int):
		app.canvas.collision_shape = str(shape_opt.get_item_metadata(i))
		_refresh_surface_inset()
		app._set_status("碰撞形状：%s" % str(shape_opt.get_item_text(i)))
		_refresh_tool_meta())
	shape_row.add_child(shape_opt)
	_collision_palette.add_child(shape_row)
	_surface_inset = SpinBox.new()
	_surface_inset.suffix = "px"
	_surface_inset.value_changed.connect(func(value: float): app.canvas.collision_surface_inset = int(value))
	var inset_row := app.UiKitScript.field_row("顶面下移", _surface_inset, 64) as HBoxContainer
	inset_row.tooltip_text = "从格子顶边向下量多少像素。用左键重涂需要调整的碰撞格。"
	_collision_palette.add_child(inset_row)

	_collision_palette.add_child(app.UiKitScript.hint_label("左键拖动涂碰撞，右键擦除。", 190))
	var collision_gen: Button = app.UiKitScript.button("自动生成碰撞…", func(): preload("res://src/ui/collision_dialog.gd").open(app), "plain")
	collision_gen.tooltip_text = "根据所选瓦片层生成碰撞；可保留原碰撞，也可清空后重画。"
	collision_gen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_collision_palette.add_child(collision_gen)
	app._coll_type_opt = type_opt
	app._coll_shape_opt = shape_opt

	# 左栏只管「给画布喂什么」（图层 + 调色板）；
	app._map_file_ctrl = preload("res://src/ui/map_file.gd").new(app)
	app._playtest_ctrl = preload("res://src/ui/playtest_controller.gd").new(app, app._map_file_ctrl)
	return col

## 左栏列表切换：which 由 place_kind / 当前类别决定——
## "tiles" 显示瓦片图集，按资产语义再分 "images"/"entities" 给摆放列表，
## "" 表示碰撞元层（无资产，显示网格提示/类型形状控件）。
func _set_palette_page(which: String) -> void:
	_asset_palette.visible = which != "" or not app.map_loaded
	_collision_palette.visible = which == "" and app.map_loaded
	for key in _palette_buttons:
		_palette_buttons[key].set_pressed_no_signal(key == which)
	var show_tiles := which == "tiles"
	var show_objects := which == "entities" or which == "images"
	if app.tile_list:
		app.tile_list.visible = show_tiles
		_tile_back.visible = show_tiles and not _tile_back.text.is_empty()
	if app.ent_list:
		app.ent_list.visible = show_objects
	# 空态遮罩跟随当前列表生命周期。
	_palette_empty_visible(app.tile_list, show_tiles)
	_palette_empty_visible(app.ent_list, show_objects)

func set_tile_back(label: String) -> void:
	_tile_back.text = label
	_tile_back.visible = app.tile_list.visible and not label.is_empty()

func _palette_empty_visible(list: ItemList, visible_now: bool) -> void:
	if list == null or not list.has_meta("_empty_node"):
		return
	var es = list.get_meta("_empty_node")
	if is_instance_valid(es):
		es.visible = visible_now

## 瓦片图集 + 图片/实体统一摆放列表。切换不重建整个左栏，只替换列表内容。
func set_asset_category(cat: String) -> void:
	if cat != "tiles" and cat != app._palette_ctrl.current_category():
		app.canvas.stamp_asset = ""
		app.canvas.stamp_thumb = null
	var kind := "tiles" if cat == "tiles" else "object"
	app._editor_state_ctrl.set_brush(kind)
	app._palette_ctrl.set_category(cat)
	app._editor_state_ctrl.sync_ui()

## 图层类型小工具（editor_layout 自用）：栈层都是瓦片层，只有碰撞是栈外元层
func _layer_type_of(i: int) -> String:
	if i == app.canvas.collision_index():
		return "collision"
	return "tiles"

## 状态栏：左侧操作提示，右侧常驻坐标/工具/脏标记

func _build_status_bar() -> PanelContainer:
	var panel_wrap: PanelContainer = app.UiKitScript.frame(SIDE_TOP, 12, 5)

	var h = app.UiKitScript.hbox(10)
	panel_wrap.add_child(h)

	app.status = app.UiKitScript.text_label("就绪", app.UiThemeScript.TEXT_DIM, app.UiThemeScript.FS_SMALL)
	app.status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(app.status)

	# 框选开关（不用快捷键）：打开后左键拖动就是框选，再点关闭回到涂刷/放置
	_select_btn = app.UiKitScript.button("框选", app._toggle_select_mode, "toggle")
	_select_btn.tooltip_text = "打开后左键拖动框选；关闭则正常涂刷 / 放置"
	h.add_child(_select_btn)
	_world_region_btn = app.UiKitScript.button("跨层搬动", app._toggle_world_region_mode, "toggle")
	_world_region_btn.tooltip_text = "框选后跨层搬动或复制；通过设置菜单选择是否搬动格图和出生点"
	h.add_child(_world_region_btn)
	# 吸附开关：关掉后摆放物可落在任意像素位置（存浮点格坐标），默认开
	_snap_btn = app.UiKitScript.button("吸附", app._toggle_snap, "toggle")
	_snap_btn.tooltip_text = "开启时对齐网格；关闭后可以自由放在两格之间。"
	_snap_btn.button_pressed = true
	h.add_child(_snap_btn)
	# 视图开关：常驻在状态栏右侧，看一眼就知道网格/碰撞显示开着没
	_grid_btn = app.UiKitScript.button("网格", app._toggle_grid, "toggle")
	_grid_btn.tooltip_text = "显示 / 隐藏网格"
	_grid_btn.button_pressed = true
	h.add_child(_grid_btn)
	_groups_btn = MenuButton.new()
	_groups_btn.text = "共享图组 ▾"
	_groups_btn.theme_type_variation = "GhostButton"
	_groups_btn.tooltip_text = "控制画布上全部共享图组、单个图组或组内图层的显示"
	_groups_btn.about_to_popup.connect(_fill_group_view_menu)
	_groups_btn.get_popup().id_pressed.connect(_toggle_group_view_item)
	_groups_btn.get_popup().hide_on_checkable_item_selection = false
	h.add_child(_groups_btn)
	_parallax_btn = app.UiKitScript.button("视差预览", func():
		app.canvas.set_parallax_preview(not app.canvas.preview_parallax)
		if app.canvas.preview_parallax:
			var playing: bool = app.canvas.play_parallax_preview()
			_set_status("视差预览 · 中键拖动镜头，或关闭后再次播放" if playing else
				"当前可见图层没有不同的视差速度")
		else:
			_set_status("视差预览已关闭")
		_refresh_view_toggles(), "toggle")
	_parallax_btn.tooltip_text = "开启时自动播放一次镜头移动。也可以按住中键或空格拖动画布。"
	h.add_child(_parallax_btn)
	_phase_choice = OptionButton.new()
	_phase_choice.tooltip_text = "预览换景图层和碰撞。试玩地图会从这里选择的相位开始。"
	_phase_choice.item_selected.connect(func(index: int):
		app.canvas.set_preview_phase(str(_phase_choice.get_item_metadata(index)))
		_refresh_view_toggles())
	h.add_child(_phase_choice)
	_fit_btn = app.UiKitScript.button("查看全图", func(): app.canvas._fit_view(), "ghost")
	_fit_btn.tooltip_text = "缩放画面，让当前可见的内容全部显示（Home）。"
	h.add_child(_fit_btn)
	# 独立的状态指示：光标位置 / 当前工具 / 未保存标记
	_meta_tool = app.UiKitScript.text_label("", app.UiThemeScript.TEXT_MUTE, app.UiThemeScript.FS_META)
	_meta_tool.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_meta_tool.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_meta_tool.custom_minimum_size.x = 120
	h.add_child(_meta_tool)

	_meta_cursor = app.UiKitScript.text_label("", app.UiThemeScript.TEXT_MUTE, app.UiThemeScript.FS_META)
	_meta_cursor.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(_meta_cursor)

	_dirty_badge = app.UiKitScript.badge("未保存", app.UiThemeScript.WARN)
	_dirty_badge.visible = false
	h.add_child(_dirty_badge)
	# 快捷键速查入口常驻状态栏（? 键同效）——功能存在但没人知道等于不存在
	var help: Button = app.UiKitScript.button("?", func(): app._open_shortcut_help(), "ghost")
	help.tooltip_text = "快捷键速查（?）"
	help.custom_minimum_size = Vector2(26, 0)
	h.add_child(help)
	return panel_wrap

## 状态栏左侧消息（覆盖「已修改」提示时不会冲掉坐标显示）

func _set_status(msg: String) -> void:
	if app.status:
		app.status.text = msg.strip_edges()
		app.status.tooltip_text = app.status.text


func _on_cursor(t: String) -> void:
	# 光标坐标走独立指示位，不再覆盖左侧操作消息
	if _meta_cursor:
		_meta_cursor.text = "光标 %s" % t


func _on_modified() -> void:
	if app.canvas.modified_flag:
		if app._map_file_ctrl != null:
			app._map_file_ctrl.note_edit()
		_set_status("已修改 —— Ctrl+S 保存")
		_refresh_dirty_badge()


## 脏标记徽章：未保存时在状态栏常驻亮起

func _refresh_dirty_badge() -> void:
	if is_instance_valid(_nav_bar):
		_nav_bar.refresh_map_label()
	if _dirty_badge:
		_dirty_badge.visible = app.map_loaded and app.canvas != null and app.canvas.modified_flag



## 状态栏右侧的层指示（工具概念已废除，这里只说「在哪一层、笔刷多大」）
func _refresh_tool_meta() -> void:
	if _meta_tool == null:
		return
	if not app.map_loaded:
		_meta_tool.text = ""
		_meta_tool.tooltip_text = ""
		_palette_hint.text = ""
		return
	var lt := _layer_type_of(app.canvas.active_layer)
	var suffix := ""
	if lt == "collision":
		_refresh_surface_inset()
		# 碰撞层没有涂抹尺寸的说法，真正要知道的是「这一笔画的是什么」
		suffix = " · %s %s" % [_collision_type_label(app.canvas.collision_type),
			_diagonal_shape_label(app.canvas.collision_shape)]
		_palette_hint.text = ""
	elif app.canvas.place_kind == "object":
		suffix = " · 选实体或图片" if app.canvas.stamp_asset == "" else " · " + app._scene_name(app.canvas.stamp_asset)
		_palette_hint.text = "选实体或图片，再单击画布摆放。选中实体可编辑内容。"
	else:
		suffix = " · 选瓦片" if app.canvas.paint_asset == "" else " · %s · %d×%d" % [
			app._scene_name(app.canvas.paint_asset), app.canvas.brush_size, app.canvas.brush_size]
		_palette_hint.text = "选瓦片后在画布拖动绘制；右键擦除。"
	if app.canvas.world_region_mode or app.canvas.select_mode:
		suffix = " · 跨层框选" if app.canvas.world_region_mode else " · 框选"
		_palette_hint.text = "拖出选区后可移动或复制。退出框选后继续绘制。"
	_meta_tool.text = "%s%s" % [app._layer_label(app.canvas.active_layer), suffix]
	_meta_tool.tooltip_text = _meta_tool.text

func _collision_type_label(t: String) -> String:
	var d: Dictionary = CollisionTypes.decl_of(app.manifest, t)
	return str(d.get("name", t))

func _refresh_surface_inset() -> void:
	var canvas = app.canvas
	var supported: bool = canvas.supports_collision_inset() and canvas.collision_shape == ""
	_surface_inset.editable = supported
	_surface_inset.max_value = maxi(0, canvas.tile_h - 1) if supported else 0

func _diagonal_shape_label(s: String) -> String:
	match s:
		"r45": return "斜坡◣"
		"l45": return "斜坡◤"
		_: return "矩形"


func _fill_group_view_menu() -> void:
	var popup := _groups_btn.get_popup()
	popup.clear()
	popup.add_check_item("显示全部适用的共享图组", 0)
	popup.set_item_checked(0, app.canvas.show_event_context)
	var drawings := preload("res://src/project/reference_index.gd").event_drawings(
		app.manifest, app.canvas.cur_map_code())
	var groups: Dictionary = app.manifest.get("eventLayers", {})
	for drawing in drawings:
		var group: String = drawing.layer
		popup.add_separator()
		_add_group_view_item(popup, str(groups[group].get("name", group)), group)
		for layer in drawing.data.get("meta", {}).get("layers", []):
			_add_group_view_item(popup, "　" + str(layer.get("name", layer.id)), group, str(layer.id))
	_refresh_group_view_menu()


func _add_group_view_item(popup: PopupMenu, label: String, group: String, layer := "") -> void:
	var index := popup.item_count
	popup.add_check_item(label, index)
	popup.set_item_metadata(index, [group, layer])

func _refresh_group_view_menu() -> void:
	var popup := _groups_btn.get_popup()
	popup.set_item_checked(0, app.canvas.show_event_context)
	for index in range(1, popup.item_count):
		if popup.is_item_separator(index):
			continue
		var item: Array = popup.get_item_metadata(index)
		popup.set_item_checked(index, not app._map_file_ctrl.group_view_hidden(item[0], item[1]))
		popup.set_item_disabled(index, not app.canvas.show_event_context or (
			item[1] != "" and app._map_file_ctrl.group_view_hidden(item[0])))


func _toggle_group_view_item(id: int) -> void:
	if id == 0:
		app.canvas.show_event_context = not app.canvas.show_event_context
		app._map_file_ctrl.refresh_event_drawings()
	else:
		var item: Array = _groups_btn.get_popup().get_item_metadata(id)
		app._map_file_ctrl.toggle_group_view(item[0], item[1])
	_refresh_group_view_menu()
	_groups_btn.text = "共享图组 ▾" if app.canvas.show_event_context else "共享图组（已隐藏） ▾"


func _refresh_view_toggles() -> void:
	var blocked: bool = not app.map_loaded
	_layer_ctrl.set_disabled(blocked)
	for control in [_geometry_menu, _select_btn, _world_region_btn, _snap_btn, _grid_btn, _fit_btn, _browse_materials, _groups_btn, _parallax_btn]:
		control.disabled = blocked
	_groups_btn.text = "共享图组 ▾" if app.canvas.show_event_context else "共享图组（已隐藏） ▾"
	_parallax_btn.set_pressed_no_signal(app.canvas.preview_parallax)
	_phase_choice.visible = not blocked and not app.canvas.phase_variants.is_empty()
	_phase_choice.clear()
	_phase_choice.add_item("全部相位")
	_phase_choice.set_item_metadata(0, "")
	for id: String in app.canvas.phase_variants:
		_phase_choice.add_item(str(app.canvas.phase_variants[id].name))
		var index := _phase_choice.item_count - 1
		_phase_choice.set_item_metadata(index, id)
		if id == app.canvas.preview_phase:
			_phase_choice.select(index)
	_refresh_tool_meta()
	for button in _palette_buttons.values():
		button.disabled = blocked
	if _grid_btn:
		_grid_btn.set_pressed_no_signal(app.canvas.show_grid)
	if _select_btn:
		_select_btn.set_pressed_no_signal(app.canvas != null and app.canvas.select_mode)
	if _world_region_btn:
		_world_region_btn.set_pressed_no_signal(app.canvas.world_region_mode)
	if _snap_btn:
		_snap_btn.set_pressed_no_signal(app.canvas == null or app.canvas.snap_to_grid)
	_layer_ctrl.refresh()
	_refresh_sel_bar()

## 选中实体信息条：类型名、内容状态与编辑入口。
## 不做属性表单——参数属内容，归内容编辑器与资产目录。
func _build_sel_bar() -> PanelContainer:
	_sel_bar = PanelContainer.new()
	var sb = app.UiThemeScript.box(Color(app.UiThemeScript.BG_PANEL, 0.94),
		app.UiThemeScript.BORDER, app.UiThemeScript.R_INNER, 8, 5)
	_sel_bar.add_theme_stylebox_override("panel", sb)
	_sel_bar.anchor_left = 0.0
	_sel_bar.anchor_top = 1.0
	_sel_bar.anchor_right = 0.0
	_sel_bar.anchor_bottom = 1.0
	_sel_bar.offset_left = 10
	_sel_bar.offset_top = -46
	_sel_bar.offset_right = 10
	_sel_bar.offset_bottom = -10
	_sel_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var h = app.UiKitScript.hbox(8)
	_sel_bar.add_child(h)
	_sel_name = app.UiKitScript.text_label("", app.UiThemeScript.TEXT, app.UiThemeScript.FS_SMALL)
	h.add_child(_sel_name)
	_sel_state = app.UiKitScript.text_label("", app.UiThemeScript.TEXT_MUTE, app.UiThemeScript.FS_META)
	h.add_child(_sel_state)
	# 眼睛开关：隐藏的是「编辑器显示替身」（objects[].visible，缺省 true），游戏侧忽略
	_sel_eye = app.UiKitScript.button("👁", Callable(), "toggle")
	_sel_eye.toggled.connect(func(v: bool): _toggle_sel_visible(v))
	_sel_eye.add_theme_font_size_override("font_size", app.UiThemeScript.FS_META)
	_sel_eye.tooltip_text = "隐藏 / 显示此实例（只影响编辑器。隐藏后可再次点这里显示。）"
	h.add_child(_sel_eye)
	var go: Button = app.UiKitScript.button("编辑交互 →", func():
		var code: String = app.selected_spr.code
		app._set_mode("content", code)
		app.project_shell.content_editor.show_first_function(code), "ghost")
	go.name = "EditInteraction"
	go.tooltip_text = "为选中的实体添加功能或修改参数（也可按 Enter）。"
	go.add_theme_font_size_override("font_size", app.UiThemeScript.FS_META)
	h.add_child(go)
	var play_here: Button = app.UiKitScript.button("在此试玩", func():
		var point: Vector2i = app.canvas.root_cell(app.selected_spr.global_position)
		app._playtest_ctrl.on_play(point), "ghost")
	play_here.name = "PlayHere"
	play_here.tooltip_text = "从这处附近开始试玩，使用当前相位和试玩配置。"
	h.add_child(play_here)
	_sel_bar.visible = false
	return _sel_bar

# —— E1 临时选点确认条（画布上沿） ——
var _pick_bar: PanelContainer = null
var _pick_label: Label = null
var _pick_ok: Button = null

## 选点模式确认条：显示宿主给的字段提示与当前候选，确认才提交目标，
## 取消 = 恢复原表单与焦点（宿主负责）。没有候选时确认禁用。
func _build_pick_bar() -> PanelContainer:
	_pick_bar = PanelContainer.new()
	var sb = app.UiThemeScript.box(Color(app.UiThemeScript.BG_PANEL, 0.96),
		app.UiThemeScript.ACCENT, app.UiThemeScript.R_INNER, 8, 5)
	_pick_bar.add_theme_stylebox_override("panel", sb)
	_pick_bar.anchor_right = 1.0
	_pick_bar.offset_left = 10
	_pick_bar.offset_top = 10
	_pick_bar.offset_right = -10
	_pick_bar.offset_bottom = 42
	_pick_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var h = app.UiKitScript.hbox(8)
	_pick_bar.add_child(h)
	_pick_label = app.UiKitScript.text_label("", app.UiThemeScript.TEXT, app.UiThemeScript.FS_SMALL)
	_pick_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pick_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(_pick_label)
	_pick_ok = app.UiKitScript.button("确认", Callable(), "primary")
	_pick_ok.disabled = true
	h.add_child(_pick_ok)
	h.add_child(app.UiKitScript.button("取消", func(): app._end_canvas_pick(false), "ghost"))
	_pick_bar.visible = false
	return _pick_bar

## 刷新选点确认条（画布发 pick_mode_picked / 进入模式时由 app 调用）
func _refresh_pick_bar() -> void:
	if _pick_bar == null or app.canvas == null:
		return
	var on: bool = app.canvas.pick_mode_active
	_pick_bar.visible = on
	if not on:
		return
	var code: String = app.canvas.pick_mode_code
	_pick_ok.disabled = code == ""
	_pick_label.text = str(app.canvas.pick_mode_hint) + ("　→  %s" % app._pick_label(code) if code != "" else "　→  （还没点）")

## 信息条内容：随选中实例刷新；没选中就整条隐藏（不占画布视线）
func _refresh_sel_bar() -> void:
	if _sel_bar == null:
		return
	var n = app.selected_spr
	if n == null or not is_instance_valid(n):
		_sel_bar.visible = false
		return
	var sid: String = n.asset
	var eid: String = n.code
	var count: int = n.functions.size()
	_sel_bar.find_child("PlayHere", true, false).visible = app.manifest.get("playtest", {}).get("spawnCell") == true
	_sel_bar.find_child("EditInteraction", true, false).visible = n.is_entity()
	# 场景实例没有实例码：只显示资产名（它不参与内容/引用体系）
	_sel_name.text = "%s  %s" % [app._scene_name(sid), eid] if eid != "" else app._scene_name(sid)
	if count == 0:
		_sel_state.text = "无附加功能" if n.is_entity() else "场景图片（用于绘制，不执行功能）"
		_sel_state.add_theme_color_override("font_color", app.UiThemeScript.TEXT_MUTE)
	else:
		_sel_state.text = "%d 个附加功能" % count
		_sel_state.add_theme_color_override("font_color", app.UiThemeScript.ACCENT_HI)
	var phase_id := preload("res://src/project/layer_preview.gd").layer_variant(app.canvas.phase_variants, n.layer_id)
	if not phase_id.is_empty():
		_sel_state.text += " · " + str(app.canvas.phase_variants[phase_id].name)
	# E2：本图引用端点拖动提示（青线/青方块 = 可拖到别的实例换落点）。
	# 只对实体且确实有本图引用字段时追加，别让无关实例也挂一句看不懂的话。
	if n.is_entity() and app.canvas != null:
		var refs: Array = app.canvas._link_handles()
		if not refs.is_empty():
			_sel_state.text += " · %d 条引用（可拖动青色圆点换目标）" % refs.size()
	if _sel_eye:
		# 静默回填（A2）：普通赋值会发 toggled → _toggle_sel_visible 再压撤销步 + 置脏，
		# 结果是「一选中实体地图就变脏」。
		_sel_eye.set_pressed_no_signal(n.visible_flag)
	_sel_bar.visible = true

## 眼睛开关：切换选中实例的编辑器可见性（objects[].visible，游戏侧忽略）。
## 走 EntityNode 的 setter（E06）：旗标与真节点 visible 同步，不能只改 meta——
## 只改旗标会出现「眼睛关了贴图还在、命中已失效」的半显隐态。
func _toggle_sel_visible(v: bool) -> void:
	var n = app.selected_spr
	if n == null or not is_instance_valid(n):
		return
	# 锁层不许改实例数据（E04）：眼睛写的是 objects[].visible，属于可落盘字段
	if app.canvas.is_layer_code_locked((n as EntityNode).layer_id):
		app._set_status(" 实例所在图层已锁定：解锁后再切换显隐")
		_sel_eye.set_pressed_no_signal((n as EntityNode).visible_flag)   # 静默回填，别连发信号
		return
	# §7.5 阶段二：显隐旗标是实例数据 → InstanceKey 差量（只记这一条）
	var pre: Dictionary = app.canvas._undo_history_ctrl.inst_rows([n])
	var via_delta := bool(pre.get("ok", false))
	if not via_delta:
		app.canvas.push_undo()
	n.visible_flag = v
	n.refresh_visual()
	if via_delta:
		app.canvas._undo_history_ctrl.inst_commit(pre.get("rows", {}))
	app.canvas._mark()

## 图层面板已收进层下拉，保留下钻点供既有调用方（editor_state.sync_ui）使用。
func _build_project_view(holder: Control) -> void:
	app.project_shell = app.ProjectShellScript.new(app)
	app.project_shell.visible = false
	holder.add_child(app.project_shell)
	app.project_shell.build()
	# 别名：视图面板的既有调用点（app.asset_panel）保持不变
	app.asset_panel = app.project_shell.asset_panel


## —— 图层面板与弹窗 ——

func _open_popup(pop: PopupPanel, size := Vector2i.ZERO, parent: Window = null) -> void:
	_popups_ctrl._open_popup(pop, size, parent)
func _popup_body(title: String, subtitle := "") -> Dictionary:
	return _popups_ctrl._popup_body(title, subtitle)
func _open_shortcut_help() -> void:
	_popups_ctrl._open_shortcut_help()
