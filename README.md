# 听澜 · 2.5D 龙娘额度挂件

听澜会从蜷尾打盹的小龙逐渐变成人形。她在桌面一角显示剩余额度，点击就能看到重置时间。

**适用于 Windows 版 [GPT-Niang 1.3.6](https://github.com/T7moris/GPT-Niang/releases/tag/v1.3.6)**。这是一个非官方扩展补丁，依赖已安装的原挂件。

[下载 Windows 补丁](https://github.com/j2523886324-crypto/tinglan-widget/releases/download/v1.0.0/Tinglan-Widget-v1.0.0-Windows.zip) · [发布说明与校验值](https://github.com/j2523886324-crypto/tinglan-widget/releases/tag/v1.0.0) · [高清演示](https://github.com/j2523886324-crypto/tinglan-widget/releases/download/v1.0.0/Tinglan-Demo.mp4) · [试听玉铃和水滴](docs/sounds.wav)

![听澜从眠龙到人形的七种形态，以及展开后的单项和双项额度。图中额度和时间为演示数据。](docs/tinglan.webp)

## 安装

1. 确认已安装 [GPT-Niang 1.3.6 Windows 版](https://github.com/T7moris/GPT-Niang/releases/tag/v1.3.6)。首次安装时，把包含 `.agents` 和 `gpt-niang-usage` 的上游根目录放在 `%USERPROFILE%\AppData\Local\Programs\GPTNiangUsage`，再按上游说明安装。已安装在其他位置时，请先看[兼容性说明](使用说明.md#安装与恢复)。
2. 下载并完整解压 **Tinglan-Widget-v1.0.0-Windows.zip** 到独立文件夹。保留两个命令文件和同级的 `files` 目录。
3. 双击 **应用新版.cmd**。脚本会校验原版文件、备份将被替换的文件，并在原守护进程运行时请求挂件重启。需要回退时，双击 **恢复原版.cmd**。

可在解压目录用 PowerShell 先做只读检查。

```powershell
powershell.exe -NoProfile -File .\files\Deploy.ps1 -Mode Check
```

## 怎么用

| 操作 | 效果 |
| --- | --- |
| 点击龙娘或角标 | 查看真实额度。单项同时显示倒计时和重置时刻，双项分行展示 |
| 右键 → 龙娘形态 → 跟随推理强度 | 根据最近发起的 Codex 桌面端对话切换形态，也可固定喜欢的一档 |
| 右键 → 龙娘形态 → 2.5D 动效 | 开关呼吸、眨眼、转头、视线跟随和发梢回摆 |
| 右键 → 声音与点击 | 切换玉铃、水滴、原版或自定义音效，调整音量和试听 |
| 右键 → 外观设置 | 分别调整人物与面板大小 |

形态依次为 **低 · 眠龙、中 · 初醒、高 · 探爪、超高 · 小翼、Max · 化形、Ultra · 凝神**。持续模式另配长发造型。不同模型的可用档位可能不同。

只切换聊天标签页时，最近发起的对话记录可能不变。联动模块只查询本地档位及时间等元数据，不读取聊天正文，也不发起模型请求。额度仍由原挂件的服务读取。预览中使用的是演示数据。

## 项目文件

- [使用说明](使用说明.md) 包含安装条件、形态联动、音效和恢复步骤。
- [听澜素材与提示词](听澜素材与提示词.md) 列出了七张透明立绘的生成过程和声音设计。
- [WPF 界面](files/new/widget.xaml)、[动效引擎](files/new/runtime/tinglan-rig.cs)和[档位读取](files/new/runtime/dragon-effort.cs)是主要实现。
- [开发与验证](docs/development.md) 说明如何在隔离目录验证补丁和重新打包。

## 来源与许可

基于 [T7moris/GPT-Niang](https://github.com/T7moris/GPT-Niang) 的 Windows 版开发。随附的十个原版文件取自上游正式发布包，用于精确恢复。感谢上游作者和贡献者。

上游程序代码与文档保留 [MIT 许可](LICENSE)。角色、音效和演示素材的来源与适用范围见[素材说明](NOTICE.md)。
