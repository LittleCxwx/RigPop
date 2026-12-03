# RigPop

<img src="assets/rigpop-icon.png" alt="RigPop 图标" width="128" height="128">

[English](README.md) | 简体中文

在 Windows 上绘制像素角色、绑定部件和制作动画。一个角色工程可导出为 Godot 角色包，
也可导出为独立运行的 Windows 桌宠。

RigPop 目前是早期演示版，界面使用简体中文。

[下载 Windows 版](#下载) · [使用说明](docs/user_guide.md) · [从源码构建](#开发)

![RigPop 的分层像素画板，显示角色预览、图层列表和时间轴](docs/screenshots/pixel-canvas.png)

*`main` 分支的分层像素画板。*

## 下载

**公开 Windows 演示版（v0.1.3）** · [下载 ZIP](https://github.com/LittleCxwx/RigPop/releases/download/v0.1.3/RigPop-0.1.3-win64.zip) · [发布说明与校验值](https://github.com/LittleCxwx/RigPop/releases/tag/v0.1.3) · [v0.1.3 使用说明](https://github.com/LittleCxwx/RigPop/blob/v0.1.3/docs/user_guide.md)

将整个 ZIP 解压到可写文件夹，然后在解压目录中双击 `RigPop.exe`。
便携版适用于 Windows 10/11 x64，显卡驱动须支持 OpenGL 3.3，无需安装 Godot 或 Python。

**开发版（`main`）。** 分层像素画板、网格形变关键帧和垂摆物理模拟可通过构建 `main` 分支体验。 [构建说明](docs/build_and_release.md)

## main 分支功能

- **绘制与导入。** 在分层像素画板上逐层绘制，导入 PSD 图层或切分精灵图集，也可以从火柴人或敲键猫模板开始。
- **绑定与动画。** 绑定父子部件，用关键帧编辑变换和网格形变，也可以逐帧绘制或替换图片。
- **物理与特效。** 用网格胶水固定配饰根部，在垂摆预览中调节各段物理，并为动作或桌宠快捷键添加程序粒子特效。
- **试演与导出。** 在游戏或桌宠试演中验证键鼠控制，导出可编辑工程、Godot 角色包或带自定义图标的 Windows 桌宠。

## 开始使用

选择角色模板或导入美术素材，在时间轴上编辑图层和动作，试演后再导出。点击角色库的文件夹图标即可找到本机工程。
迁移到其他电脑时，把工程的 JSON 和 PNG 素材一起搬移。

详细的编辑与导出操作见 [使用说明](docs/user_guide.md)。

## 开发

使用 **Godot 4.7.2 stable 标准版**。

1. 克隆或下载本仓库。
2. 在 Godot 中导入根目录 `project.godot`，等待资源导入完成。
3. 按 **F5** 运行应用。

构建 Windows 程序还需要 PowerShell 7 和 Python 3.12。
构建命令与打包步骤见 [构建与发布](docs/build_and_release.md)。

## 文档

| 文档 | 内容 |
| --- | --- |
| [使用说明](docs/user_guide.md) | 角色编辑、动画、试演与导出 |
| [数据契约](docs/format.md) | 工程数据与导出格式 |
| [构建与发布](docs/build_and_release.md) | Windows 构建、应用图标与程序分发 |
| [开发指南](docs/development.md) | 架构、模块边界与验证 |

## 参与贡献

通过 [GitHub Issues](https://github.com/LittleCxwx/RigPop/issues) 报告问题或讨论改动。
提交代码前请阅读 [AGENTS.md](AGENTS.md) 和 [开发指南](docs/development.md)。

## 许可证

RigPop 的原创代码和文档采用 [MIT License](LICENSE)。
第三方组件及另有声明的素材保留各自的许可，详见 [第三方声明](THIRD_PARTY_NOTICES.md)。

用户导入或创作的图片与角色，其权利仍归相应权利人所有。
