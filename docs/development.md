# 开发与验证

## 目录

| 路径 | 用途 |
| --- | --- |
| `files/new` | 在原挂件上替换或新增的 WPF、PowerShell、C#、素材和测试 |
| `files/original` | 上游 Windows 1.3.6 正式包中用于还原的十个原文件 |
| `files/checksums.json` | 每个目标文件的相对路径和 SHA-256 |
| `files/Deploy.ps1` | 核对目录、版本与哈希，备份和替换文件，向挂件发送正常退出请求 |
| `tools` | 打包、隔离测试和音效合成工具 |

`files/new` 只包含有变化的部分。主程序使用上游的额度服务、监督进程和原有图库。默认启动路径和配置格式需与 [GPT-Niang 1.3.6](https://github.com/T7moris/GPT-Niang/releases/tag/v1.3.6) 匹配。

## 校验和打包

在仓库根目录执行。打包工具只使用 Python 3.9 或更高版本的标准库。

```powershell
python tools/package.py --check
python tools/package.py
```

产物位于 `dist`。打包脚本按清单收录文件，再检查压缩包中的每个文件和文档链接。下载页面的校验清单还包含演示视频的哈希。

`.gitattributes` 会保留补丁文件的原始换行和编码。修改目标文件后应更新清单中的 `new` 哈希，再更新部署脚本中的清单哈希。原版文件应保持与上游一致。`prior` 字段仅列出本补丁早期测试版本中可升级文件的哈希。

## 隔离测试

在 Windows PowerShell 中运行下列命令。测试脚本在新建的临时目录中模拟用户目录，检查安装、重复执行、恢复、文件被占用和本地改动保护。退出后删除测试目录。

```powershell
powershell.exe -NoProfile -File .\tools\Test-Package.ps1
```

完整界面测试需要带上游依赖的目录。应用补丁后，在 `gpt-niang-usage` 下运行以下测试。每个测试使用独立的 Windows PowerShell 进程。声音测试将测试播放器的样本置零，保留系统和挂件的音量设置。

```powershell
foreach ($name in 'dragon-effort','dragon-ui','tinglan-motion','tinglan-sound') {
    powershell.exe -NoProfile -STA -File ".\tests\$name.test.ps1"
    if ($LASTEXITCODE -ne 0) { throw "测试失败 $name" }
}
```

验证使用的上游压缩包是 `gpt-niang-usage-widget-v1.3.6-windows.zip`。其 SHA-256 为 `0daa54dd454a76721a0539c856c392e3c6ccdb76886637f85d44c637cdaa272d`，可与[上游校验清单](https://github.com/T7moris/GPT-Niang/releases/download/v1.3.6/SHA256SUMS.txt)对照。

## 音效

可选的 `python tools/synthesize.py` 需要 NumPy。它在 `build/audio` 下重建玉铃和水滴的 WAV 片段，不会改动已经安装的音效。
