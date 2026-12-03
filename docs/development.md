# 开发指南

本文件记录当前实现、模块边界和开发验证。产品入口见 [英文首页](../README.md) 与
[中文首页](../README_ZH.md)，后续工作见 [开发计划](roadmap.md)。

## 开发环境

工程使用 Godot 4.7.2 stable 标准版、GDScript 与 GL Compatibility 渲染。
主场景为 `editor/main.tscn`；Windows 发布程序为 `RigPop.exe`。
源码打开、导出模板与便携包构建步骤见 [构建与发布](build_and_release.md)。

## 当前能力清单

以下清单作为功能承接与回归检查的基线，不代表已完成全部产品规划。

| 工作流 | 当前能力 |
| --- | --- |
| 独立应用 | 中文原生 Control 界面、统一主题与图标、四个固定工作区、可滚动面板 |
| 角色库 | Q 版蓝衣冒险家、灵犀、人形基础、史莱姆与空结构；新建、复制、改名、保存重开、最近工程、未保存确认 |
| 部件 | 添加、删除、父子挂接、位置、旋转、枢轴、独立绘制层级、可见性、替换图片、画布拖动；多关节 FK 链与手柄 |
| 像素 | 铅笔、橡皮、填充、取色、调色与色板、连续笔画撤销、裁边、画布、最近邻重采样 |
| 动作 | 新增、复制、改名、删除、长度、FPS、循环、位置和角度关键帧、逐帧换图、多动作叠加、优先级与移动锁定 |
| 预览 | 拖动选帧、拖移/交换关键帧、播放暂停、倍率、镜像、上一帧洋葱皮、骨骼与枢轴辅助、整数缩放与平移 |
| 图片与图集 | PNG、JPG、WebP 导入预览；规则行列图集切帧；整体精灵图或部件换图 |
| PSD 与预设 | psd-tools 独立辅助程序、图层预览、名称匹配与手动映射、原画位置与源文件保存；小兽/人形骨架、9 个动作、自定义骨骼预设 |
| 控制 | 键盘捕获、键鼠设备与三种鼠标键选择、持续移动、点按、长按、双击、冲突检查、失焦与快捷键隔离 |
| 游戏试演 | 独立地图场景、墙、障碍、出生点、相机、移动与碰撞、招手叠加、速度与碰撞半径、复位 |
| 桌宠 | 单实例受管理试演、真实透明窗口、左拖移动、右拖整数缩放、置顶、漫游、动作叠加、轮廓凸包穿透、右键菜单与退出 |
| 存取 | 格式校验、安全相对路径、未知模块保留、图片身份独立、临时写入与备份、工程副本 |
| Godot 导出 | 可实例化场景、按角色 ID 分目录、可复用运行源码、PNG 与 JSON、manifest、独立演示工程 |
| 桌宠导出 | 预构建 Windows 宿主、PCK 与外部角色数据；宿主不含编辑界面或游戏控制器 |

Windows 的任务栏样式与窗口显隐由 `platform/windows/` 的小型 GDExtension 在进程内执行，
只接受本进程窗口句柄。PSD 解码通过 `helpers/psd/RigPopPsd/` 的随包辅助程序完成；
Godot 侧只接收版本化 JSON 与 PNG。PSD 辅助程序不进入普通角色运行包。

骨架与整体精灵图使用同一部件模型，不强制头、手或腿。动画播放与技能执行分别建模；
当前游戏试演包含移动、碰撞与动作，不提供技能执行器。`core/action_player.gd` 在游戏与
桌宠中共用，按轨道和子节点检测冲突；关节为 `kind=joint` 的透明层级节点，不包含网格蒙皮或 IK。
操作步骤见 [使用说明](user_guide.md)，数据和导出约定见 [数据契约](format.md)。

## 界面主题

色值、字阶与控件皮肤集中在 `editor/theme.gd`，图标集中在 `editor/icons.gd`。
面板只组合控件，不单独定义颜色或另加皮肤。当前约定：

- 色板从品牌标记的主紫 `#8D40BF` 派生：保留色相、把彩度压到极低，得到紫灰纸底盘
  `#F2EEF8`。这是"紫灰纸"而不是薰衣草糖果色，否则控件会互相糊在一起、输入框发灰。
- 只有一种底盘色和一档墨色文字；分区用 1 px 细线，不给控件加边框。
- 信号色只有一个暖色（赭红 `#B24A31`），与紫互补，只用于播放头、关键帧、未保存标记
  这类"当前"状态。整屏没有第二个饱和色。
- 画布保持中性深色 `#1E1C22` 而不是紫色：像素工具需要中性背景才能判色准。
- 字号四档：11 分区标题、12 说明、13 正文与控件、16 品牌；字重只分 500 与 600。
- 顶栏品牌标记使用 `assets/rigpop-mark.png`（52×48 两倍资源，运行时双线性缩到 26×24），
  不使用绘制图标。
- 页签选中态用底线而不是填充块；主操作是全屏唯一的实心墨色按钮。

## 模块与依赖

```text
core/               角色模型、动作求值、输入手势与撤销历史
services/           工程事务存取与模板素材
editor/             工作区、检查器、画布、像素工具、时间轴和编辑命令
runtime/shared/     共用角色视图
runtime/game/       地图、碰撞、输入与动作叠加
runtime/desktop/    原生透明窗口、拖动、漫游与桌面输入
exporters/          独立目录导出与明文运行模板
assets/             应用图标、中文字体与示例素材
tests/              核心、编辑器、桌宠验证与截图
tools/              模板下载、构建、源码同步与打包
docs/               使用、格式、构建、开发与验收文档
```

模型不引用界面或文件系统。工程服务负责 JSON 与 PNG，编辑器通过服务保存；
运行视图只接收角色模型与贴图。游戏与桌面适配层相互独立。
RigPop 工程不在运行时依赖外部 FlufflightDemo 目录。

`editor/app.gd` 负责文档状态、撤销和工作区协调。界面控件由 `editor/workspace_controls.gd`
创建，PSD 和图片导入由 `editor/asset_import.gd` 负责，网格、胶水和物理编辑由
`editor/mesh_editing.gd` 负责。编辑模块共用应用的文档事务，画布与检查器通过这些模块调用编辑命令。

`exporters/runtime_sources.json` 是 Godot 角色包的运行源码清单。源码模式直接读取清单内的
原文件。构建脚本为发布版编辑器生成 `exporters/generated/` 下的明文副本，该目录由 Git 忽略。
调整运行时依赖时更新清单，再通过 `tools/build.ps1` 重新构建发布版。

## 验证

根据改动范围选择检查，完整验证记录和实际覆盖边界见 [验收记录](validation.md)。

```powershell
# 将路径替换为自己的 Godot 4.7.2 console 程序。
$godot = 'C:\Tools\Godot\Godot_v4.7.2-stable_win64_console.exe'

# 完成构建后运行与 Windows Release 工作流相同的测试。
./tools/test.ps1 -Godot $godot

# 核心、编辑与导出回归。
& $godot --headless --path . --script tests/run_tests.gd

# 通过实际鼠标事件检查部件选择、添加与撤销重做。
& $godot --headless --path . --script tests/part_interaction_test.gd

# 逐帧绘制、整图换帧、存取导出及颜色弹窗对比度。
& $godot --headless --path . --script tests/pixel_frames_test.gd

# 键鼠绑定、时间轴拖动、动作仲裁与多关节保存导出。
& $godot --headless --path . --script tests/animation_interaction_test.gd
# 实际窗口、截图与单实例桌宠试演。
& $godot --path . --script tests/animation_interaction_test.gd -- --native-preview

# 在实际窗口运行同一套件，并生成截图。
& $godot --path . --script tests/run_tests.gd

# 对最终便携包进行独立目录成品检查。
./tools/verify_package.ps1
```

源码检查覆盖结构校验、层级循环、路径穿越、格式版本、动作保持采样、叠加轨道、
存取回读、图片身份、撤销重做、图集导入、独立帧、手势互斥、失焦、碰撞、导出与布局。
Windows 成品检查覆盖保存、重开、三种导出与导出桌宠启动。

## 文档维护

- README.md 与 README_ZH.md 保持内容对应，作为稳定的项目首页。
- 操作说明写入 user_guide.md，构建细节写入 build_and_release.md。
- 实现说明写入本文件，验证证据写入 validation.md，后续工作写入 roadmap.md。
- 新的专题或补充说明使用独立文档，不把任务过程和修改计划堆入 README。
- [历史产品规划](product_spec.md) 是设计快照，不作为当前功能已完成的证明。
