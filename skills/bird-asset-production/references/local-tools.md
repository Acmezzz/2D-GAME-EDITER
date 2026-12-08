# 本机工具和入口

路径和默认值为本机核对快照（2026-12-08）。打开目标工程、读取本机工具说明和实时报出的参数再调用。此前试验记录用于选起点。

| 工具 | 本机入口与用法 |
| --- | --- |
| Game Assets Studio（内部名称 Acme Studio） | `D:/Game/BIRD/GAME ASSETS STUDIO/GAME ASSETS STUDIT/Game Assets Studio.exe`。优先使用已连接的工作室 MCP。可执行文件加 `--mcp` 提供 stdio 服务。源码同目录，MCP 工具定义在 `src-tauri/src/mcp-tools.json`，先看实际 schema 和 `README.md` |
| Rigby2D | `D:/Game/Rigby2D/rigby2d.exe`。样片用 Rigby2D MCP 批改骨骼和事件，经 `sample_pose` 对齐命中、`export_sprite_sheet` 导出图集。实机骨骼包使用 CLI 导出，先核对当前服务和目标运行时 |
| Effekseer 与 effekseer-vfx | `D:/Game/Effekseer/Tool/Effekseer.exe` 用于打开、检查和调节 `.efkefc`。使用已安装的 `effekseer-vfx` 技能从配方编译时读取其当前说明，渲染使用游戏实际选用的 Godot 渲染器 |
| Rive | `D:/Game/Rive/Rive.exe`。已做 UI/HUD 状态动画样片，接入前在目标 Godot 和导出平台验证播放器、状态机输入与打包 |
| Blender | 以往安装目录为 `D:/steam/steamapps/common/Blender`，本次核对未在该目录找到可执行文件。样片 `Outputs/sword-slash-04-blender/` 保留了 `.blend` 和出帧脚本，可在确认当前安装路径后复用。适合大角度透视、体积和多机位出帧 |
| Godot、Python 和 FFmpeg | Godot 在 `D:/steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe`。脚本用 `D:/AI/Anaconda/envs/pytorch/python.exe`，用于蒙版、图集、关键帧对比和确定性加工。FFmpeg 用于转码、对比影片和音频拼接 |
| SVG、Canvas、WebGL | SVG 用来定轮廓、剪裁和部件结构。HTML/Canvas 或 WebGL 适合快速做可交互预览或生成帧。接入时选择图集、矢量资源或移植到 Godot 着色器，按游戏目标平台验收 |

## 工作室调用

- 生图用 `generate_image`，有版式时先用 `preview_layout` 校验相对画幅和区域。参考图编辑用 `edit_image`。放大用 `upscale_image`。音频用 `generate_sound` 或 `generate_music`。按实时 schema 填字段，界面独有的高级选项用桌面端设置。
- 用 `inspect_asset` 看图或试听，必要时用 `list_assets` 查找 ID。用 `export_asset` 或界面的项目导出拿到成品。图库和默认外部输出分别在工作室目录下的 `Library/` 和 `Outputs/`，以工具返回的实际路径为准。正式项目只接收选定产物。
- 模型根目录为 `D:/Game/BIRD/GAME ASSETS STUDIO/Models/`，工作室按本机配置解析模型与运行环境。生成完用 `release_engine` 释放这次 MCP 会话载入的模型。若本任务启动了桌面工作室，完成导出后释放模型并关闭本次打开的窗口。

## 已在用的模型和对比起点

| 模型 | 用途和设置 |
| --- | --- |
| MOSS-Image | 文生图、版式生图。工作室的起点为 ER-SDE / Beta、25 步、CFG 3，SLG 默认开启且只跳第 22 层，提示词增强默认关闭。对比时锁定提示词、尺寸、版式框和种子。多层 `22,24,26` 在该风格样片中减弱了风格 |
| FLUX.3 Image Klein 蒸馏版 | 参考图编辑，工作室当前为 INT8、Euler / Simple、16 步、CFG 1，优先用蒸馏版。有多个编辑对象可圈区域，输出整张 RGB 图，框外仍可能改变。对修改要求直接描述要做的事与要保留的内容 |
| Kandinsky ImageSR 2.0 | AI 放大 2×/4×，细节重绘 `creativity=4`。用于显示尺寸确有需要的资产，最后看细节重绘是否改变了轮廓和画风 |
| MOSS SoundEffect v2.0 | 音效。按声源、动作、距离、空间和尾音描述，分生成起音、主体或余响的情况按用途选择 |
| YuE2-3B BF16 | 器乐 BGM，有 ABC 工作流。角色、区域主题和可复用旋律可优先用它。可复用导出时的 ABC 继续编辑，然后试听模型输出 |
| Stable Audio 3 Medium | 直接用描述生成 BGM。适合按场景快速出不同配器与氛围供试听，保留 YuE2 作为另一条线 |

## 样片

在工作室的 `Outputs/` 下按任务找现成素材和验证记录。

- `rigby-character-animation/试验说明.md` 有四个绘画与绑定路径的对照和 Godot 骨骼兼容验证。`sword-slash-02-cutout-v2/` 有拆件挥剑、中间帧和图集。
- `shader-effekseer-lab/` 有 Compatibility 火球和闪电 A/B、试玩工程以及可编辑粒子工程。`rive-hud-lab/` 有 HUD 状态动画和预览入口。
- `Kandinsky-4x-compare/` 有放大、纯色去底和边缘比较。`FLUX.3 Pose Flat Background/` 有换姿势和底色约束样片。
- `JRPG BGM Final Selection/` 和 `YuE2 ABC Edit/` 有试听、AB 对比或乐谱。此前偏好 YuE2，项目内按具体场景试听决定。
