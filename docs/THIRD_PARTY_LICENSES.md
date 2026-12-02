# 第三方许可证声明

本项目使用了以下第三方开源项目的代码或设计：

## bili-music

**项目地址**：https://github.com/Jmiao11/bili-music  
**许可证**：MIT License  
**版权**：Copyright (c) 2026 Jmiao11  

**复用模块**：
- Bilibili WBI 签名算法（`src-tauri/src/wbi.rs`）
- 游客身份管理逻辑（`src-tauri/src/guest_playurl.rs`）
- B 站搜索与本地重排算法（`src-tauri/src/search.rs`）

**修改说明**：
- 适配 ZTMusic 现有 Rust 项目结构
- 集成到现有 Provider 体系
- 移除 Vue 前端依赖

**许可证全文**：
```
MIT License

Copyright (c) 2026 Jmiao11

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## BBPlayer

**项目地址**：https://github.com/bbplayer-app/BBPlayer  
**许可证**：MIT License  
**版权**：Copyright (c) 2025 Roitium  

**参考设计**（未直接复用代码）：
- 跨平台歌曲匹配业务逻辑（LCS 相似度算法）
- 歌词自动匹配流程
- B 站搜索策略匹配（BV/AV 号识别、短链解析）

**修改说明**：
- 参考其匹配算法设计思路
- 根据 ZTMusic TypeScript 技术栈重新实现
- 调整权重与阈值以适配网易云 → B 站场景

**许可证全文**：
```
MIT License

Copyright (c) 2025 Roitium.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## 其他依赖

项目使用的 npm / Cargo 依赖的许可证信息见：
- `package.json` + `pnpm-lock.yaml`（前端依赖）
- `src-tauri/Cargo.toml` + `Cargo.lock`（Rust 依赖）

主要第三方库：
- **Svelte 5**：MIT License
- **Tauri 2**：Apache-2.0 OR MIT
- **reqwest**（Rust HTTP 客户端）：Apache-2.0 OR MIT
- **serde / serde_json**：Apache-2.0 OR MIT

---

**免责声明**：

本项目仅供个人学习与技术交流使用。音乐数据来自第三方 API，版权归网易云音乐、哔哩哔哩及各版权方所有。请勿用于商业用途。

Bilibili 音源功能在平台及内容授权允许的范围内提供播放资源，默认使用游客身份，不绕过会员限制、付费限制或平台风控。用户使用时须遵守哔哩哔哩的《用户协议》《社区规则》及相关法律法规。
