# 听澜 · 龙娘额度挂件 1.1.0

在 Codex 窗口旁显示官方额度或中转余额。当单次输入达到 272,000 Token，角标会显示对话名。点「新对话接续」可以在原项目准备一份新草稿。

[下载当前 Windows 补丁](https://github.com/j2523886324-crypto/tinglan-widget/archive/refs/heads/main.zip) · [使用及隐私说明](使用说明.md) · [旧版 1.0.0](https://github.com/j2523886324-crypto/tinglan-widget/releases/tag/v1.0.0)

## 安装和升级

1. 先安装 [GPT-Niang 1.3.6 Windows 版](https://github.com/T7moris/GPT-Niang/releases/tag/v1.3.6)，目录要求见[安装与恢复](使用说明.md#安装与恢复)。长上下文功能需要内置 SQLite，建议使用 Node.js 24。
2. 将下载的 ZIP 解压到独立文件夹，打开 `tinglan-widget-main`，双击 `应用新版.cmd`。支持从原版和听澜 1.0.0 升级。双击 `恢复原版.cmd` 可回退到 GPT-Niang 1.3.6。

## 日常操作

| 入口 | 功能 |
| --- | --- |
| 点击金额 | 查看中转消费、缓存命中率和请求统计。点龙娘或面板收起 |
| 点击长上下文提示旁的序号 | 切换目标对话，悬停查看输入量和时间 |
| 新对话接续 | 本轮结束后提取最近三轮文字节选，在原项目预填新对话，由你补充并发送 |
| 右键 → 龙娘形态 | 跟随剩余额度或固定形象，开关 2.5D 动效 |
| 右键 → 声音与点击 | 选择玉铃、水滴或自定义音效 |

**隐私提醒**　中转模式会向当前配置的兼容站点查询余额。长上下文提醒来自本地用量记录，实际计费以站点为准。接续文件含对话文字，保存在本机，不随补丁分发。详见[文件和隐私](使用说明.md#文件和隐私)。

## 项目文件

- [使用说明](使用说明.md) 包含安装条件、形态联动、音效和恢复步骤。
- [听澜素材与提示词](听澜素材与提示词.md) 列出了旧版七张透明立绘的生成过程和声音设计。
- [WPF 界面](files/new/widget.xaml)、[动效引擎](files/new/runtime/tinglan-rig.cs)和[对话接续](files/new/runtime/handoff.mjs)是主要实现。
- [开发与验证](docs/development.md) 说明如何在隔离目录验证补丁和重新打包。

## 来源与许可

基于 [T7moris/GPT-Niang](https://github.com/T7moris/GPT-Niang) 的 Windows 版开发。随附的十三个原版文件取自上游正式发布包，用于精确恢复。感谢上游作者和贡献者。

上游程序代码与文档保留 [MIT 许可](LICENSE)。角色、音效和演示素材的来源与适用范围见[素材说明](NOTICE.md)。
