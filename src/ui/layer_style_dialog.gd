extends RefCounted

const Kit := preload("res://src/ui/ui_kit.gd")
const Fields := preload("res://src/ui/field_widgets.gd")
const Frame := preload("res://src/ui/map_game_preview.gd")
const Styles := preload("res://src/project/visual_styles.gd")
const FrameDialog := preload("res://src/ui/game_frame_dialog.gd")

static func open(app, layer_id: String) -> void:
	var canvas: EditorCanvas = app.canvas
	var index := canvas._layer_index_of(layer_id)
	if index < 0:
		return
	var layer: Dictionary = canvas.layers_decl()[index]
	var current: Callable = app._map_file_ctrl.document_guard()
	var original: Dictionary = layer.get("visualStyle", {}).duplicate(true)
	var pool := Styles.styles(app.manifest)
	var shell: Dictionary = app._popup_body("视觉样式 · " + str(layer.name),
		"选择游戏提供的画面效果，例如水面波浪。改参数后可预览指定时刻，再决定是否应用。", true)
	var pop: PopupPanel = shell.pop
	FrameDialog.keep_on_focus_loss(pop)
	var body: VBoxContainer = shell.body
	var picker := OptionButton.new()
	picker.name = "VisualStylePicker"
	picker.add_item("沿用游戏默认")
	picker.set_item_metadata(0, "")
	for id in pool:
		picker.add_item(pool[id].get("name", id))
		picker.set_item_metadata(picker.item_count - 1, id)
		if original.get("id") == id:
			picker.select(picker.item_count - 1)
	if not original.is_empty() and not pool.has(original.id):
		picker.add_item("未声明：" + str(original.id))
		picker.set_item_metadata(picker.item_count - 1, original.id)
		picker.select(picker.item_count - 1)
	body.add_child(Kit.field_row("样式", picker))
	var inputs := Kit.vbox(6)
	body.add_child(inputs)
	var overrides := {}
	var commits: Array[Callable] = []
	var notice := Kit.hint_label("", 450)
	body.add_child(notice)
	var rebuild := func():
		for child in inputs.get_children():
			inputs.remove_child(child)
			child.queue_free()
		commits.clear()
		var id: String = picker.get_selected_metadata()
		notice.text = "此样式未在当前清单声明，原值会保留。" if id != "" and not pool.has(id) else ""
		var values: Dictionary = overrides.get_or_add(id,
			original.get("params", {}).duplicate(true) if id == original.get("id") else {})
		for field in pool.get(id, {}).get("fields", []):
			var key: String = field.id
			var initial: Variant = values.get(key, _default(field))
			var widget := Fields.build(field, initial, func(value: Variant):
				values[key] = value
				return true)
			widget.ctl.name = "VisualStyleField_" + key
			commits.append(widget.commit)
			inputs.add_child(Kit.field_row(str(field.get("name", key)), widget.ctl, 112))
	picker.item_selected.connect(func(_i: int): rebuild.call())
	rebuild.call()
	var collect_style := func() -> Dictionary:
		if not current.call():
			notice.text = "地图已更改。请关闭并重新打开样式。"
			return {}
		for commit in commits:
			commit.call()
		var id: String = picker.get_selected_metadata()
		if id == "":
			return {"value": null}
		var value := {"id": id, "params": overrides[id].duplicate(true)}
		for issue in Styles.problems(app.manifest, value):
			if issue.severity == "error":
				notice.text = "%s：%s" % [issue.suffix, issue.message]
				return {}
		return {"value": value}
	var apply := func():
		var result: Dictionary = collect_style.call()
		if result.is_empty():
			return
		pop.hide()
		await canvas.layer_set_param(index, Styles.LAYER_KEY, result.value)
		app._editor_state_ctrl.sync_ui()
	var preview := Kit.button("预览当前参数…", func():
		var result: Dictionary = collect_style.call()
		if not result.is_empty():
			Frame.open_style(app, layer_id, result.value, pop), "ghost")
	preview.disabled = not Frame.available(app)
	preview.tooltip_text = "游戏还没有提供地图画面预览。可先保存样式，再在游戏中查看。" if preview.disabled else ""
	var actions := Kit.popup_buttons(apply, pop.hide, "应用样式")
	actions.add_child(preview)
	actions.move_child(preview, 1)
	body.add_child(actions)
	app._open_popup(pop)

static func _default(field: Dictionary) -> Variant:
	if field.has("default"):
		return field.default
	if field.kind == "choice":
		var first: Variant = field.options[0]
		return first.v if first is Dictionary else first
	return Fields.default_for(field)
