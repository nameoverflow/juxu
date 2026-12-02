> **If you are an AI agent**, read [README_AGENTS.md](README_AGENTS.md) first.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/hero-light.svg">
    <img alt="句序 Juxu — 纯本地神经中文输入法" src="docs/assets/hero-light.svg" width="100%">
  </picture>
</p>

<p align="center">
  <a href="#核心优势">核心优势</a> ·
  <a href="#支持方案">支持方案</a> ·
  <a href="#快速安装">快速安装</a> ·
  <a href="#双端架构与原生体验">双端体验</a> ·
  <a href="#构建与验证">构建与验证</a> ·
  <a href="#问题反馈与本地诊断日志">问题反馈</a> ·
  <a href="#参与贡献">参与贡献</a> ·
  <a href="#开源协议与词库来源">开源协议</a>
</p>

---

**句序（Juxu）** 是一款面向 **macOS** 与 **iOS** 的纯本地神经中文输入法。所有词典与模型权重均在设备端离线运行，统一驱动**全拼（26 键 / 九宫格 T9）、小鹤双拼、小鹤音形、86 / 98 / 新世纪五笔与仓颉三 / 五 / 六代**，让每一种中文输入方式都能享受由 **[RWKV-7](https://github.com/BlinkDL/RWKV-LM)** 驱动的整句上下文感知与低延迟输入体验。

---

## 核心优势

### 1. 纯本地、不联网、零隐私问题
- **完全离线运行**：词典与语言模型全部内置在本地，打字过程不发任何网络请求，不收集按键记录，也不会向云端上传你的输入内容。
- **瞬时启动、极低内存占用**：词典与模型权重通过只读内存映射（`mmap`）直接加载，冷启动约 `1 ms`，常驻内存轻盈无负担。
- **数据只属于你**：个人词库与打字习惯仅保存在本机或你的个人 Apple Keychain；macOS 语音输入同样支持纯本地离线模型（Whisper / Qwen3-ASR / Apple 端侧语音），遇到密码框和无痕窗口时自动拦截。

### 2. 拼音、双拼、形码均支持整句输入与上下文感知
- **全方案统一整句体验**：无论使用全拼 / 九宫格 T9、小鹤双拼与音形，还是 86 / 98 / 新世纪五笔与仓颉三 / 五 / 六代，都能直接整句连打并结合前文语境选字，形码与双拼不再局限于传统静态查表。
- **选一次就记住，跨方案互通**：手动选过的新词、人名或专有名词会立即生效，下次直接排在前面；就算临时在全拼、双拼、五笔、仓颉之间切换，个人词条依然实时互通。
- **自然中英混输**：不用反复切中英文，直接混合输入即可，常见英文词与大小写（如 `iPhone`、`macOS`、`GitHub`）会自动识别保留，无需手动维护词表。

### 3. 最强 RNN 架构 RWKV-7 驱动，丝滑准确
- **天生适合输入法的语言模型**：内置专为端侧定制的轻量 **[RWKV-7](https://github.com/BlinkDL/RWKV-LM)** 神经语言模型。相比传统靠堆超大静态词库的方案，它能以很小的体积持续记住上文语境，长句连打更准、更自然。
- **端侧硬件加速，跟手不掉帧**：底层直接利用 Apple Silicon 的 ARM64 NEON 向量指令加速推理，五笔逐键响应不到 `0.25 ms`，全拼与九宫格整句解码在 120Hz 高刷屏上依然流畅跟手。
- **移动端智能防误触**：在 iOS 键盘上，引擎会结合手指实际落点、下一键预测与个人拇指偏习惯自动纠错，盲打按偏、漏按或双指按反也能准确救回。

---

## 支持方案

三大体系共 **9 套输入方案**，支持毫秒级热切换与个人词条实时跨方案共享：

| 体系 | 支持方案 | 核心能力 |
| :--- | :--- | :--- |
| **拼音体系** | 全拼（26 键 / iOS 九宫格 T9）、小鹤双拼、小鹤音形 | 神经整句连打、声母简拼、多音字纠偏、中英混输、音形消歧 |
| **五笔体系** | 86 版五笔、98 版五笔、新世纪（06）五笔 | 四码唯一上屏、第五码顶字、**无空格整句连打**、跨版本自动适配编码 |
| **仓颉体系** | 仓颉三代、仓颉五代、仓颉六代 | 五码规则、键帽字根提示、`z` 万能反查、结合上下文排序重码 |

---

## 快速安装

### macOS（Apple Silicon）

#### 方式一：一行命令安装 / 升级（推荐，免注销、零拦截）

```sh
curl -fsSL https://raw.githubusercontent.com/nameoverflow/juxu/main/scripts/install-macos.sh | sh
```

脚本会自动校验 SHA-256、安装至 `/Library/Input Methods/Juxu.app`（首次写入需验证一次管理员密码 / Touch ID，设为 `staff` 组可写后后续升级免密）并自动注册拉起启用确认，**无需手动寻找隐藏目录、无需注销或重启**，安装完成后按 `Ctrl + Space`（或地球键 🌐）即可切换使用。

#### 方式二：`.pkg` 安装向导

前往 [GitHub Releases](https://github.com/nameoverflow/juxu/releases/latest) 下载 `Juxu-*-macOS-arm64.pkg` 打开安装（首次若提示无法验证开发者，在「系统设置 → 隐私与安全性」底部点击一次「仍要打开」即可），安装器会自动写入 `/Library/Input Methods/Juxu.app` 并立即启用输入法。

---

### iOS（iOS 16+，侧载自签）

#### 方式一：下载 `.ipa` 侧载（AltStore / SideStore / Sideloadly / TrollStore）

1. 前往 [GitHub Releases](https://github.com/nameoverflow/juxu/releases/latest) 下载最新的 `Juxu-*-iOS-arm64.ipa`。
2. 使用 **AltStore / SideStore / Sideloadly**（免费 Apple ID 可 7 天自动续签）或 **TrollStore** 安装到 iPhone / iPad；**安装时请保留键盘扩展（`JuxuKeyboard.appex`）**。
3. 前往手机「设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → **句序**」启用即可离线打字（宿主 App 与键盘扩展通过同 Team Keychain 自动同步设置与个人词库）。

#### 方式二：macOS + Xcode 重签直装真机（给 AI Agent 的一行 Prompt）

如果你在 Mac 上连着 iPhone 且装了 Xcode，直接把下面这一行发给 Claude Code / Codex / Cursor 等 AI 助手，让它自动下载最新 `.ipa`、用你的 Apple ID 个人证书重签并安装到真机：

```text
请从 https://github.com/nameoverflow/juxu/releases/latest 下载最新的 Juxu-*-iOS-arm64.ipa 并解压 Payload/Juxu.app，查找我本机 Xcode 已登录的 Apple Development 签名证书、Team ID 和对应设备（通过 `xcrun devicectl list devices`），为宿主 App（`Juxu.app`）和键盘扩展（`PlugIns/JuxuKeyboard.appex`）改写唯一的 Bundle ID 与匹配的个人 `.mobileprovision`，注意将两者 `Info.plist` 中的 `JuxuSettingsGroup` 与签名 entitlements 中的 `keychain-access-groups` 均设为显式 `<TEAM_ID>.im.juxu.settings`（不要原样嵌入通配 `<TEAM_ID>.*`，否则 iOS Keychain 会报 -34018），先签 `JuxuKeyboard.appex` 再签 `Juxu.app`，最后通过 `xcrun devicectl device install app` 安装到我连接的 iPhone。
```

---

## 双端架构与原生体验

仓库包含 5 个 Geisha 包，核心引擎来自 [`juxu_core`](https://github.com/nameoverflow/juxu-core)（`v0.1.16`），通过 [`objc`](https://github.com/geisha-lang/objc.gsa) 直接调用 Apple 原生框架：

- **`macos/`**：原生 AppKit 输入法，支持横 / 竖排候选浮窗（深浅色自适应）、毛玻璃模式切换提示、偏好设置窗与 26 键打字演练台，以及可选的本地语音输入浮窗。
- **`ios-keyboard/`**：贴合 iOS 原生手感与尺寸的键盘扩展，支持多指快速连打、按键放大气泡与长按选符号、退格上滑清行与下滑撤回、长按键盘变触控板移动光标、剪贴板与短信验证码快捷胶囊。
- **`ios-app/`**：原生宿主应用，内置启用指南与实时试打区、输入方案与规则设置、个人 26 键触控热区偏移图与词库管理。
- **`shared/`**：跨端共享会话管理、智能成对标点、中英/数字自动空格与 Keychain 词库同步。
- **`train/`**：端侧 RWKV-7 模型的语料打包与训练工具链。

---

## 构建与验证

确保本机已安装 [Geisha](https://github.com/geisha-lang/geisha.gsa) 编译器（默认路径 `~/.geisha/bin/geisha`）与 Apple Command Line Tools / Xcode：

```sh
make check        # 对 shared、macos、ios-keyboard、ios-app、train 全部 5 个包执行类型检查
make test         # 运行全部 Geisha 单元与快照对偶测试套件
make macos-app    # 编译并签名 macOS 输入法 macos/build/Juxu.app (arm64-apple-macosx14.0)
make app          # 编译 Qwen3-ASR 辅助进程与完整 macOS 输入法包 build/Juxu.app
make pkg          # 构建 macOS 向导安装包 build/Juxu-*-macOS-arm64.pkg
make install      # 安装并注册启用至 /Library/Input Methods/Juxu.app
make previews     # 渲染 macOS 2x Retina 候选窗与设置页预览图至 build/previews/
make ios-sim-app  # 编译并签名 iOS 模拟器包 ios-app/build/Juxu.app (含 JuxuKeyboard.appex)
make ios-app      # 编译 iOS 真机包 ios-app/build/Juxu-device.app (arm64-apple-ios16.0)
make ios-ipa      # 打包 iOS 侧载安装包 build/Juxu-*-iOS-arm64.ipa
make train-cli    # 编译 Micro-RWKV-7 训练命令行工具 train/build/juxu-train
```

---

## 问题反馈与本地诊断日志

句序内置**纯本地输入与选词诊断日志**功能（用于排查选词不准、切分异常、纠错误判或触控误触），**全程仅保存在本地，不会自动联网上传**，你可以按需随时开启或清空：

- **macOS**：在偏好设置中开启「记录输入与选词诊断日志」，日志保存于 `~/Library/Application Support/Juxu/eval_log.jsonl`，可在设置页直接点击「在 Finder 中显示日志」或「清空日志」。
- **iOS**：在句序 App 中开启「记录输入与选词诊断日志」，可在 App 内一键导出 `juxu_ios_eval_log.jsonl` 或清空日志。

### 用 AI Agent 从日志收集并反馈问题（Prompt 参考）

如果你想让 Claude Code、Codex、Cursor 等 AI 助手帮你从本地日志里提取复现样例并整理成 GitHub Issue，可以直接使用下面这段 Prompt（**要求必须先征得你同意读取，并在脱敏确认后才可提交**）：

```text
请帮我从句序的本地诊断日志（macOS 默认路径 ~/Library/Application Support/Juxu/eval_log.jsonl，或我提供的 juxu_ios_eval_log.jsonl）中分析并整理输入法问题（如首选不准、切分错误、纠错误判、退格重打等），准备提交给 https://github.com/nameoverflow/juxu/issues。注意：1. 读取日志前必须先向我说明要读取的文件路径和用途并征得我明确同意；2. 严禁直接上传原始日志文件，必须剔除所有可能包含个人隐私、姓名、账号、地址、密码或私密聊天上下文的内容，只保留最小化、脱敏后的编码与候选对比复现样例；3. 整理好的 Issue 标题、复现样例与脱敏结果必须先完整展示给我逐条核对并经我明确同意后，才可提交或发布。
```

---

## 参与贡献

欢迎提交 Issue、功能建议或 Pull Request！

**句序由 [Geisha](https://github.com/geisha-lang/geisha.gsa) 编程语言开发。** 如果你想参与代码贡献或自行定制构建，请先了解并安装 Geisha：

1. **安装与了解 Geisha**：
   - 前往 Geisha 语言官方仓库：**[github.com/geisha-lang/geisha.gsa](https://github.com/geisha-lang/geisha.gsa)** 查看语言规范、安装步骤与工具链说明。
   - 安装完成后，可直接在终端运行 `geisha guide` 阅读与当前编译器版本严格同步的语言速查指南，或运行 `geisha doc <module>` 查阅标准库与项目模块 API。
2. **明确仓库分工**：
   - **本仓库（`nameoverflow/juxu`）**：macOS / iOS 双端壳层、UI 交互、词典资源、安装脚本与模型训练管线。
   - **内核仓库（[`nameoverflow/juxu-core`](https://github.com/nameoverflow/juxu-core)）**：零依赖通用输入法内核、词典格式编译、整句束搜索、触控热区模型与 Micro-RWKV-7 推理引擎。
3. **提交前验证**：
   - 改动代码后请运行 `make check && make test` 确保全部包的类型检查、静态诊断与单元测试通过；涉及 macOS / iOS 端改动请同时验证 `make macos-app` 或 `make ios-sim-app`。

### 给 AI Coding Agent 的一行 Prompt 参考

如果你使用 Claude Code、Codex、Cursor 等 AI 编程助手参与贡献，可以直接把下面这一行发给它：

```text
请先阅读 README_AGENTS.md；本项目由 Geisha（https://github.com/geisha-lang/geisha.gsa）编写，修改代码前请确认已安装 geisha 编译器，先运行 `geisha guide` 与 `geisha doc <module>` 查清语法和精确 API，改动后执行 `make check && make test` 验证全部包通过。
```

---

## 开源协议与词库来源

- **仓库本体源代码**：采用 **[WTFPL v2](LICENSE)** 协议。
- **第三方词库与派生词典**：`resources/dicts/` 中的二进制词典、读音表、Emoji 词表与语言模型统计由 `resources/raw-tables/` 中的第三方开源数据经 `juxu-core` 编译生成，所有原始词表及协议原文均已随仓库提供并沿用各自上游协议，详见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)：
  - **五笔 86 码表**：[rime/rime-wubi](https://github.com/rime/rime-wubi)（`LGPL-3.0`）
  - **五笔 98 码表**：[lotem/rime-wubi98](https://github.com/lotem/rime-wubi98)（`GPL-3.0`）
  - **新世纪（06）五笔码表**：[g178253/rime-wubi06](https://github.com/g178253/rime-wubi06)（`Apache-2.0`）
  - **仓颉三代 / 五代 / 六代码表**：[cangjie-system/rime-cangjie-integrated](https://github.com/cangjie-system/rime-cangjie-integrated)（`LGPL-3.0`）、[rime/rime-cangjie](https://github.com/rime/rime-cangjie)（`LGPL-3.0`）、[rime-aca/rime-cangjie6](https://github.com/rime-aca/rime-cangjie6)（`GPL-3.0`）
  - **拼音读音与规范字表**：[mozillazg/pinyin-data](https://github.com/mozillazg/pinyin-data)（`MIT`）
  - **Emoji 候选词表**：[iDvel/rime-ice](https://github.com/iDvel/rime-ice)（`GPL-3.0`）
