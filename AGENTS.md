# AI Agent 开发入口

开始修改 ZTMusic 代码前，必须阅读并遵守 [`.github/copilot-instructions.md`](.github/copilot-instructions.md) 中的全部规则，特别是 **“跨端运行时差异：共享架构 ≠ 行为一致（强制规则）”**。它是本仓库 AI 开发规则的唯一维护位置；不要在这里复制一套容易过时的规则。

如需了解现有架构、开发命令和构建方式，同时参考 [`CLAUDE.md`](CLAUDE.md)。跨端修改必须区分 Windows WebView2、Android System WebView 及对应原生媒体/网络栈，未做真实平台验证时必须明确标注。
