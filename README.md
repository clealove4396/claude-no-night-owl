# claude-no-night-owl

Claude Desktop 简体中文界面的本地小补丁：把夜间问候里的「夜猫子」去掉。

- `您好，夜猫子` → `您好`
- `夜貓子，您好` → `您好`
- 其他语言的同类 night-owl 昵称问候也会替换成中性的 `Hello`

## 前置要求

- Windows 10 / 11 x64
- Claude Desktop
- PowerShell 5.1 和 Git
- 已克隆上游中文补丁仓库：[javaht/claude-desktop-zh-cn](https://github.com/javaht/claude-desktop-zh-cn)

```powershell
git clone https://github.com/javaht/claude-desktop-zh-cn.git ..\claude-desktop-zh-cn
```

## 安装

在仓库目录运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 `
  -PatchDir ..\claude-desktop-zh-cn
```

不传 `-ClaudePath` 时脚本会尝试自动寻找 `%LOCALAPPDATA%\AnthropicClaude\app-*`。如果 Claude 装在自定义位置，请加 `-ClaudePath "<app 目录>"`，例如：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 `
  -PatchDir ..\claude-desktop-zh-cn `
  -ClaudePath "C:\Users\<用户名>\AppData\Local\AnthropicClaude\app-<版本>"
```

脚本会关闭 Claude、重跑中文补丁、替换问候语并重启 Claude。可选参数：`-SkipRepatch`、`-NoRestart`。

## 卸载

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1 `
  -PatchDir ..\claude-desktop-zh-cn
```

卸载会恢复上游中文补丁仓库中被改动的文件并重新应用上游补丁（官方原始问候语会回来）。

## 说明

- 这是第三方本地资源覆盖补丁（overlay patch），不是 Anthropic 官方插件，与 Anthropic 无关联。
- 依赖上游中文补丁，会修改其 `resources\` 下的语言资源，并修改 Claude 安装目录里的 `app.asar`；修改后应用原签名失效。
- Claude Desktop 更新可能覆盖补丁，更新后重新运行 `install.ps1` 即可。
- 仅用于本地界面文字调整，不涉及模型服务或账号数据。
- 许可证：[MITNC-1.1](LICENSE)（source-available，非 OSI open source）。
