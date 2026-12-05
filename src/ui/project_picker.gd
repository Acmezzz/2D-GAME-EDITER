extends RefCounted
## 项目选择页与最近项目。

const Kit := preload("res://src/ui/ui_kit.gd")
const Th := preload("res://src/ui/ui_theme.gd")
const SettingsCfg := "user://settings.cfg"

var host

func _init(h) -> void:
	host = h

func load_projects() -> void:
	var cf := ConfigFile.new()
	if cf.load(SettingsCfg) == OK:
		var dirs = cf.get_value("projects", "dirs", [])
		if dirs is Array:
			for d in dirs:
				if str(d) != "" and not host.project_dirs.has(str(d)):
					host.project_dirs.append(str(d))
		var names = cf.get_value("projects", "names", {})
		if names is Dictionary:
			host.project_names = (names as Dictionary).duplicate()
		host.cur_project_dir = str(cf.get_value("projects", "last", ""))
		# 兼容单项目旧格式
		var old := str(cf.get_value("project", "dir", ""))
		if old != "" and not host.project_dirs.has(old):
			host.project_dirs.append(old)
			if host.cur_project_dir == "":
				host.cur_project_dir = old

func _save_projects() -> void:
	var cf := ConfigFile.new()
	cf.set_value("projects", "dirs", host.project_dirs)
	cf.set_value("projects", "names", host.project_names)
	cf.set_value("projects", "last", host.cur_project_dir)
	cf.save(SettingsCfg)

## 登记一个项目到列表头（最近使用置顶）；名字取清单 projectName，缺省用目录名。
func remember_project(dir: String, pname: String) -> void:
	host.project_dirs.erase(dir)
	host.project_dirs.push_front(dir)
	host.project_names[dir] = pname if pname != "" else dir.get_file()
	host.cur_project_dir = dir
	_save_projects()

func _forget_project(dir: String) -> void:
	host.project_dirs.erase(dir)
	host.project_names.erase(dir)
	if host.cur_project_dir == dir:
		host.cur_project_dir = ""
	_save_projects()

# —— 项目选择页 ——
func show_picker(err := "") -> void:
	for c in host.get_children():
		host.remove_child(c)
		c.queue_free()
	var background := ColorRect.new()
	background.color = Th.BG_BASE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(background)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 640
	card.add_theme_stylebox_override("panel", Th.box(Th.BG_PANEL, Th.BORDER, 12, 24, 20))
	center.add_child(card)

	var v := Kit.vbox(14)
	card.add_child(v)
	v.add_child(Kit.text_label(str(ProjectSettings.get_setting("application/config/name")), Th.TEXT, 26))
	v.add_child(Kit.hint_label("打开游戏项目，开始画地图、摆放角色和物件、添加功能。", 520))
	if err != "":
		v.add_child(Kit.wrap_label(err, 520, Th.ERR))
	var head := Kit.hbox(12)
	head.add_child(Kit.section_label("最近项目"))
	head.add_child(Kit.spacer())
	head.add_child(Kit.button("打开项目文件夹…", _pick_project, "primary"))
	v.add_child(head)
	if host.project_dirs.is_empty():
		var empty := Kit.empty_state("", "还没有项目", "点击「打开项目文件夹」，选择已接入编辑器的游戏项目。")
		empty.custom_minimum_size.y = 106
		v.add_child(empty)
		return

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = minf(float(host.project_dirs.size()) * 64.0, 320.0)
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := Kit.vbox(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for dir in host.project_dirs:
		list.add_child(_project_row(str(dir)))

## 移除只删最近项目记录，不修改工程文件。
func _project_row(dir: String) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", Th.box(Th.BG_BASE, Th.BORDER, Th.R_CONTROL, 12, 8))
	var row := Kit.hbox(10)
	card.add_child(row)
	var info := Kit.vbox(3)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	info.add_child(Kit.clipped_label(str(host.project_names.get(dir, dir.get_file())), Th.TEXT, Th.FS_MD))
	info.add_child(Kit.clipped_label(dir, Th.TEXT_DIM, Th.FS_SMALL))
	row.add_child(Kit.button("打开", func(): _open_project(dir)))
	var forget := Kit.button("移除记录", func():
		_forget_project(dir)
		show_picker(), "ghost")
	forget.tooltip_text = "从最近项目中移除，工程文件保留"
	row.add_child(forget)
	return card

## 从列表里选一个项目打开；清单坏了就回选择页并说明原因。
func _open_project(dir: String) -> void:
	var m := EditorManifest.load_from(dir)
	if m.has("_error"):
		show_picker(m["_error"])
		return
	if not await host._enter_project(dir, m):
		show_picker("项目已在另一个窗口打开，已将它切到前台。")

func _pick_project() -> void:
	var fd := FileDialog.new()
	fd.title = "打开项目文件夹"
	fd.ok_button_text = "选择文件夹"
	fd.cancel_button_text = "取消"
	fd.display_mode = FileDialog.DISPLAY_LIST
	fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	fd.access = FileDialog.ACCESS_FILESYSTEM
	# 选完/取消都释放：否则每次点「打开项目」都会留下一个隐藏对话框
	fd.dir_selected.connect(func(dir: String):
		fd.queue_free()
		_open_project(dir))
	fd.canceled.connect(func(): fd.queue_free())
	host.add_child(fd)
	fd.popup_centered(Vector2i(700, 500))
