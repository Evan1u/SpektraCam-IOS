<p align="center"><img src="docs/icon.png" width="120" alt="Spektra Cam 图标"></p>

<h1 align="center">Spektra Cam 拨盘版</h1>

<p align="center">用拨盘操作的 iPhone 胶片相机。<br><a href="README.md">English</a> · <a href="../../releases/latest">下载</a> · <a href="INSTALL.md">安装说明（英文）</a></p>

拍下的照片会像真胶片一样冲洗：选一卷胶片，选一种相纸，按快门前就能看到颜色。全部在手机上完成，照片不会上传。

- **拨盘在角落里。** 胶片和相纸合在一个拨盘上，相机参数一个，焦段在拇指边。不用的时候会缩小。
- **拍摄时 41 款胶片，编辑时全部 121 款，** 都有大白话说明，不用知道 Portra 400 是什么。
- **拍完还能改。** 点开照片就能换胶片，调光线、冷暖、对比、颜色和颗粒。原图不会被改动。
- **默认浅色，** 设置里可以换深色。支持中文和英文。

<p align="center"><img src="docs/screenshots/demo.png" width="100%" alt="App 的四个画面：拍摄、选胶片和相纸、调相机参数、编辑"><br><sub>从左到右：拍摄、选胶片和相纸、调相机参数、拍完再编辑。1.0.0 版的真实界面，截自没有摄像头的模拟器，所以画面里的景物是后来放进去的。景物取自原版 App 的说明页。</sub></p>

## 安装

它不在 App Store 上，要用你自己的 Apple 账户签名，免费账户就行。需要 iOS 18 或更高版本的 iPhone、一台电脑和一根数据线。

**最省事的办法是交给你的 AI 助手。** 打开能在你电脑上运行命令的助手（比如 Claude Code），插上 iPhone，把这句话发给它：

> 帮我把 Spektra Cam 装到我的 iPhone 上。阅读 https://github.com/Evan1u/SpektraCam-IOS/blob/main/INSTALL.md 并照着做。需要我点击或输入时告诉我。

想自己动手，照着 [INSTALL.md](INSTALL.md) 做。**暂时不要用 SideStore：** 从 2026 年 12 月底起，它的 Apple 账户登录一直失败。

有两点要知道：

- **免费账户签名的 App 7 天后会打不开。** 这是苹果的规定。用同样的方法再装一次，就能接着用。
- **更新或修复时不要删除 App。** 删除会清掉里面的照片和配方。

目前只在 iPhone 17 Pro Max 上用过，其他机型应该能用，但还没人试过。有问题请提 [issue](../../issues)，写明机型和系统版本。

## 来源和许可

这是 HLyu3 的 [Spektra Cam](https://github.com/HLyu3/SpektraCam) 2.2.5 的非官方修改版，从 2027 年 1 月开始修改：新的界面和图标，换镜头更顺（见[更新记录](CHANGELOG.md)）。这个版本的问题请在这里反馈，不要找 HLyu3。

胶片引擎来自 JamesQiu2005 的 [SpektraLab](https://github.com/JamesQiu2005/SpektraLab) 2.5.0（GPL-3.0-or-later），胶片和相纸数据来自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)（CC BY-SA 4.0）。代码按 [GPL-3.0-or-later](LICENSE) 分发。完整的致谢和商标说明见[英文版](README.md#credits-and-license)。
