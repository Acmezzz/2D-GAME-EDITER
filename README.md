# 2D GAME EDITER

基于 Godot 4.7.2 的通用 2D 游戏内容编辑器。**不绑定任何具体游戏**：
每个游戏工程只要按规范放入 `editor/editor_manifest.json`，编辑器打开即用；
多个工程可在编辑器里按项目列表切换、并行开发。

## 文档

| 文档 | 定位 |
|---|---|
| [docs/EDITOR_FEATURES.md](docs/EDITOR_FEATURES.md) | **编辑器功能权威描述**：架构、全部功能、快捷键、已知边界 |
| [docs/GAME_SIDE_STANDARD.md](docs/GAME_SIDE_STANDARD.md) | **游戏侧 AI 接入指南**：模块声明、数据读取及交付验收；详细字段见[数据协议参考](docs/GAME_SIDE_PROTOCOL.md) |
| [docs/EDITOR_MCP.md](docs/EDITOR_MCP.md) | **编辑器 EXE 的 MCP**：Codex 接入、工具参数、截图、草稿、试玩与发布 |
| [docs/EDITOR_SOURCE_INDEX.md](docs/EDITOR_SOURCE_INDEX.md) | **源码索引**：编辑器维护时查各文件职责 |

## 快速上手

Windows 发布包：将 `2D游戏编辑器.exe` 与 `2D游戏编辑器.pck` 放在同一目录，双击 EXE。从源码启动则使用：

```
godot --path "<编辑器源码目录>"     # 从源码启动（主场景 src/editor.tscn）
```

首次使用：启动页「打开项目文件夹…」选定游戏工程 → 读清单 → 开始编辑。
之后启动会自动打开上次的项目；顶栏「文件 ▾ → 切换项目…」可回到项目列表。

日常三条主线：

1. **地图**（默认视图）：左栏选图层和资产，画布**左键放置、右键擦除**。
   普通图层可画瓦片、放角色或物件；碰撞层用来画游戏中可以碰到的边界和区域。
   底栏「共享图组」可以连续勾选或隐藏组内图层。「视差预览」开启后会自动播放一次，也可用中键拖动镜头。正交地图的矩形碰撞笔刷可设置「顶面下移」，让碰撞面贴合画出来的平台表面。
2. **内容编辑器**（顶栏「内容」）：从左列选实例，在中间的编排画布查看和新增编排，在右列填写功能与内容参数。也可从地图选中实体后点「编辑交互」，直接进入它的内容。
3. **资产目录**（顶栏「资产」）：实体图鉴；给类型挂「自带功能」，按图清点实例分布，删除前查引用。

`Esc` 回到地图视图；`?` 查快捷键。

正式地图在编辑期间被其他会话更新时，保存会保留本地草稿，并提供「复制为新地图」。

## 目录结构

```
src/
├── app.gd / editor.tscn   宿主：项目列表与切换、快捷键、模式切换、跨控制器委托
├── core/                  常量、撤销栈
├── project/               清单读取与校验、项目审计、试玩启动
├── map/                   地图存取、格式常量与瓦片变换互转、数据校验、导出、侧栏动作
├── assets/                资产声明归一化、内置种类、碰撞类型池、图像探测
├── canvas/                画布宿主与控制器（绘制 / 输入 / 左右键语义执行 / 选区）
├── content/               功能/条件/步骤/音频/时机声明池、五段身份数、内容文件读写
├── mcp/                   编辑器本体的内容制作 MCP
└── ui/                    设计系统、布局骨架、三面板、各种弹窗
tests/                     数据层回归、图形编辑工作流及独立游戏样例
tools/                     发布验收(release_check.py)、截图、迁移与性能采样
mcp/                       开发期 Node 验证工具，不随 EXE 导出
docs/                      EDITOR_FEATURES + GAME_SIDE_STANDARD
```

## 验证

完整的源码发布验收（Python 3.9+、Godot 编辑器和可用的图形桌面）：

```powershell
python tools/release_check.py --godot "C:\path\to\Godot.exe" --logs tools/shots/release-check
```

验收在临时副本中执行，包含干净导入、Godot 脚本诊断、源码编译、单测、刷怪试点及四套图形流程。命令以非零退出码报告失败，分阶段日志保存在 `--logs` 指定的目录。此命令不导出 EXE。

用 Godot 的 `Windows Desktop` 预设导出后，对导出的 EXE 再跑一次发布包验收：

```powershell
python tools/test_authoring_mcp.py --editor "dist/2D游戏编辑器.exe" --godot "C:\path\to\Godot.exe" --logs tools/shots/package-check
```

测试在临时游戏工程中验证 MCP 鉴权、草稿、地图编辑与发布、截图和试玩。分发时保留同名 `.pck`、使用和接入文档，以及 Godot 的许可证和版权声明。

已有导入缓存时，可以单独跑数据层回归：

```
godot --headless --path . --script res://tests/run_tests.gd
```


## 约定（改代码前必读）

- **含 `await` 的委托链必须每层 `await`**：漏一层协程就被丢弃、调用方立即返回，
  且 `--check-only` 查不出来。
- 所有项目数据写盘只走 `MapStore.write` / `write_json` / `write_text`
  （原子替换、历史轮转、写后缓存失效）。
- 连续控件（SpinBox）只在失焦 / 回车 / 松手时提交；离散控件即时写盘。
- 画布手势状态收敛在 `EditorCanvas.gesture` 单一枚举里：起手 `begin_gesture`、松手 `end_gesture`，
  不要新增独立布尔手势位。
- 注释会过时：判断某段代码是否还活着，用 `rg` 查调用点，不要信文件头注释。
