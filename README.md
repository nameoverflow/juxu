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
  <a href="#快速安装macos-apple-silicon">快速安装</a> ·
  <a href="#双端架构与原生体验">双端体验</a> ·
  <a href="#构建与验证">构建与验证</a> ·
  <a href="#参与贡献">参与贡献</a> ·
  <a href="#开源协议与词库来源">开源协议</a>
</p>

---

**句序（Juxu）** 是一款 100% 纯 **[Geisha](https://github.com/geisha-lang/geisha.gsa)** 编写、面向 **macOS** 与 **iOS** 的纯本地神经中文输入法。所有词典与模型权重均在设备端离线运行，统一驱动**全拼（26 键 / 九宫格 T9）、小鹤双拼、小鹤音形、86 / 98 / 新世纪五笔与仓颉三 / 五 / 六代**，让每一种中文输入方式都能享受由 **RWKV-7** 驱动的整句上下文感知与低延迟输入体验。

---

## 核心优势

### 1. 纯本地、不联网、零隐私问题
- **完全离线运行**：核心引擎、全方案词典与神经语言模型全部随包常驻本地，输入过程零云端请求、零按键统计、零后台上传，从架构上杜绝隐私泄露。
- **零拷贝低占用**：所有二进制词典（`*.wbdict` / `pinyin.pydict` / `english.endict`）与量化权重（`wubi_aux.wbaux`）均通过 POSIX `mmap` 只读映射，模型权重 **Dirty RSS = 0**，冷启动映射仅 `~1 ms`。
- **数据归属用户**：个人词库与触控热区校准数据仅保存在本机或你的个人 Apple Keychain 中；macOS 可选语音输入同样支持纯本地端侧模型（Whisper / Qwen3-ASR / Apple 端侧语音），并自动拦截密码框与无痕窗口。

### 2. 拼音、双拼、形码均支持整句输入与上下文感知
- **一套神经内核，全方案一视同仁**：无论是全拼 / T9、小鹤双拼与小鹤音形，还是 86 / 98 / 06 五笔与仓颉三 / 五 / 六代，均接入同一套整句解码与上下文感知引擎，不再让形码与双拼停留在静态查表时代。
- **跨方案一次学习（1-Shot Online Learning）**：概率层在线个性化（`PersonalContinuations`）在你手动选词或造词后即时生效，一次选词即可记住专有名词与常用表达，并在全拼、双拼、五笔、仓颉之间实时互通（附带 8 步提交状态回滚环）。
- **无感中英混输**：基于音系/码空间结构、连续词频先验与统一 RWKV 概率标尺自动平衡中英候选与大小写保留，无需手工维护白名单。

### 3. 最强 RNN 架构 RWKV-7 驱动，丝滑准确
- **天生契合输入法的线性循环架构**：内置专为端侧输入法定制的 **Micro-RWKV-7** 语言模型（7 层、`d=320`、`INT8` 量化 + `MTP-2` 双音节前瞻救回）。相比传统 N-gram 静态词库，RWKV-7 以恒定内存与逐键 $O(1)$ 状态递推捕获长距离上下文语义，无需臃肿词库即可实现高准确率整句解码。
- **ARM64 NEON 硬件向量加速**：底层由 Geisha `std.simd` 直接编译为 ARM64 NEON 指令，五笔定长逐键 `< 0.25 ms`，26 键 / T9 全拼纯神经束搜索轻松跑满 **120Hz ProMotion** 帧预算。
- **触控热区联合纠错**：融合 **2D 连续触点高斯似然 + 神经下一键热区先验（`nextKeyPriors`）+ 双指换位/漏键/多键纠错 + 每键个人拇指偏移 EMA 在线校准**，移动端盲打依然稳准丝滑。

---

## 支持方案

三大体系共 **9 套输入方案**，支持毫秒级热切换与个人词条实时跨方案共享：

| 体系 | 支持方案 | 核心能力 |
| :--- | :--- | :--- |
| **拼音体系** | 全拼（26 键 / iOS 九宫格 T9）、小鹤双拼、小鹤音形 | 纯神经整句束搜索、声母简拼、多音字正音、中英混输、音形混合消歧 |
| **五笔体系** | 86 版五笔、98 版五笔、新世纪（06）五笔 | 定长四码唯一上屏、第五码顶字、**流式无空格整句连打**、跨版本自动重推导编码 |
| **仓颉体系** | 仓颉三代、仓颉五代、仓颉六代 | 五码规则、键帽字根提示、`z` 万能反查、上下文重码排序 |

---

## 快速安装（macOS Apple Silicon）

### 方式一：一行命令安装 / 升级（推荐，免注销、零拦截）

```sh
curl -fsSL https://raw.githubusercontent.com/nameoverflow/juxu/main/scripts/install-macos.sh | sh
```

脚本会自动校验 SHA-256、安装至 `/Library/Input Methods/Juxu.app`（首次写入需验证一次管理员密码 / Touch ID，设为 `staff` 组可写后后续升级免密）并自动注册拉起启用确认，**无需手动寻找隐藏目录、无需注销或重启**，安装完成后按 `Ctrl + Space`（或地球键 🌐）即可切换使用。

### 方式二：`.pkg` 安装向导

前往 [GitHub Releases](https://github.com/nameoverflow/juxu/releases/latest) 下载 `Juxu-*-macOS-arm64.pkg` 打开安装（首次若提示无法验证开发者，在「系统设置 → 隐私与安全性」底部点击一次「仍要打开」即可），安装器会自动写入 `/Library/Input Methods/Juxu.app` 并立即启用输入法。

---

## 双端架构与原生体验

整个仓库分为 5 个纯 Geisha 包，直接依赖 [`juxu_core`](https://github.com/nameoverflow/juxu-core)（`v0.1.16`，热路径零 C FFI / 零 JSON 编解码）、[`objc`](https://github.com/geisha-lang/objc.gsa)（Geisha 原生 Objective-C Runtime 与 Blocks 桥接）与 [`json`](https://github.com/geisha-lang/json.gsa)：

- **`shared/`（`juxu_shared`）**：跨端数据模型、智能成对标点、中英/数字自动空格状态机，以及异步串行持久化的 `JuxuSession`（单激活方案词典懒加载、iOS 同 Team Keychain `zlib` 压缩同步）。
- **`macos/`**：纯 AppKit 驱动的 `InputMethodKit` 输入法，含单行/竖排候选浮窗（深浅色自适应）、液态玻璃模式提示 `FloatingHUD`、5 分栏偏好设置窗与 26 键触控演练台，以及按需加载的语音输入模块（`AVAudioEngine` + `vDSP` 11 频段频谱浮窗）。
- **`ios-keyboard/`**：对齐 iOS 原生 4 行几何（竖屏 `273pt` / 横屏与 iPad `204pt`）、全键因果序多指 Rollover、按键放大气泡与长按派生字符、退格上滑清行与下滑撤回、全键盘长按光标触控板、剪贴板与短信验证码提取胶囊、自绘边缘渐隐候选条与折行展开面板。
- **`ios-app/`**：4 分栏原生 UIKit 宿主应用，提供启用指南与实时试打区、输入方案与规则设置、**26 键个人触控热区偏移图**与评测统计、个人词库管理。
- **`train/`**：基于 Geisha 编写的端侧 Micro-RWKV-7 语料打包与蒸馏 / QAT 训练管线。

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
make train-cli    # 编译 Micro-RWKV-7 训练命令行工具 train/build/juxu-train
```

---

## 参与贡献

欢迎提交 Issue、功能建议或 Pull Request！

**句序（包括本仓库全部双端壳层与底层通用输入法内核）100% 由 [Geisha](https://github.com/geisha-lang/geisha.gsa) 编程语言开发。** 如果你想参与代码贡献或自行定制构建，请先了解并安装 Geisha：

1. **安装与了解 Geisha**：
   - 前往 Geisha 语言官方仓库：**[github.com/geisha-lang/geisha.gsa](https://github.com/geisha-lang/geisha.gsa)** 查看语言规范、安装步骤与工具链说明。
   - 安装完成后，可直接在终端运行 `geisha guide` 阅读与当前编译器版本严格同步的语言速查指南，或运行 `geisha doc <module>` 查阅标准库与项目模块 API。
2. **明确仓库分工**：
   - **本仓库（`nameoverflow/juxu`）**：macOS / iOS 双端壳层、UI 交互、词典资源、安装脚本与模型训练管线。
   - **内核仓库（[`nameoverflow/juxu-core`](https://github.com/nameoverflow/juxu-core)）**：纯 Geisha 零依赖通用输入法内核、词典格式编译、整句束搜索、触控热区模型与 Micro-RWKV-7 推理引擎。
3. **提交前验证**：
   - 改动代码后请运行 `make check && make test` 确保全部包的类型检查、静态诊断与单元测试通过；涉及 macOS / iOS 端改动请同时验证 `make macos-app` 或 `make ios-sim-app`。

### 给 AI Coding Agent 的一行 Prompt 参考

如果你使用 Claude Code、Codex、Cursor 等 AI 编程助手参与贡献，可以直接把下面这一行发给它：

```text
本项目 100% 由 Geisha（https://github.com/geisha-lang/geisha.gsa）编写，修改代码前请先确认已安装 geisha 编译器，务必先运行 `geisha guide` 阅读语法与避坑指南、用 `geisha doc <module>` 查清精确 API 签名，改动后执行 `make check && make test` 验证全部包通过后再提交。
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
