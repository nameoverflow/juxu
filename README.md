# 句序 (Juxu)

100% 纯 [Geisha](https://github.com/geisha-lang/geisha.gsa) 编写、面向 **macOS (`InputMethodKit`)** 与 **iOS (`UIInputViewController` 虚拟键盘扩展 + 原生 `UIKit` 宿主 App)** 的多方案输入法，统一驱动**全拼（26 键 / 九宫格 T9）、小鹤双拼、小鹤音形、86 / 98 / 新世纪五笔与仓颉三 / 五 / 六代**。

底层直接依赖：
- [`juxu_core`](https://github.com/nameoverflow/juxu-core)（`v0.1.9`，纯 Geisha 通用输入法内核，热路径零 C FFI / 零 JSON 编解码）
- [`objc`](https://github.com/geisha-lang/objc.gsa)（`v0.1.0`，Geisha 原生 Objective-C Runtime 与 Apple Blocks 桥接库）
- [`json`](https://github.com/geisha-lang/json.gsa)（`v0.1.0`，基于 `parsec` 的 JSON 解析与序列化库）

## 快速安装（macOS Apple Silicon）

### 方式一：一行命令安装 / 升级（推荐，免注销、零拦截）

```sh
curl -fsSL https://raw.githubusercontent.com/nameoverflow/juxu/main/scripts/install-macos.sh | sh
```

自动校验 SHA-256、安装至 `/Library/Input Methods/Juxu.app`（首次写入需验证一次管理员密码/Touch ID，设为 `staff` 组可写后后续升级免密）并自动注册拉起启用确认，**无需手动找隐藏目录、无需注销或重启**，装完直接按 `Ctrl + Space`（或地球键 🌐）切换输入。

### 方式二：`.pkg` 安装向导

前往 [GitHub Releases](https://github.com/nameoverflow/juxu/releases/latest) 下载 `Juxu-*-macOS-arm64.pkg` 打开安装（首次若提示无法验证开发者，在「系统设置 → 隐私与安全性」底部点一次「仍要打开」即可），安装器会自动写入 `/Library/Input Methods/Juxu.app` 并立即启用输入法。

## 核心特性

1. **纯 Geisha 零拷贝 `mmap` 通用内核 (`juxu-core`)**：
   - 同时编译至 `aarch64-apple-darwin`、`aarch64-apple-ios` 与 `aarch64-apple-ios-sim` 原生代码。
   - 定长形码/音形词典（`*.wbdict` `WBDICT03`）、精简汉字读音与多音词表（`pinyin.pydict` `PYDICT03`）、英文词库（`english.endict`）与量化语言模型（`wubi_aux.wbaux` `WBAUX003`）全部只读 `mmap` 映射，模型权重零 Dirty RSS。
   - 冷启动映射 `~1 ms`；五笔定长逐键 `< 0.25 ms`，26 键/T9 全拼纯神经束搜索满足 120Hz ProMotion 帧预算。
2. **三大体系共 9 套输入方案毫秒级热切换**：
   - **拼音体系**：全拼（支持 26 键与 iOS 九宫格 T9、声母简拼、中英混输）、小鹤双拼、小鹤音形。
   - **五笔体系**：86 版五笔、98 版五笔、新世纪（06）五笔（支持定长四码唯一上屏、第五码顶字与流式无空格整句连打，跨版本共享个人词条并实时重推导编码）。
   - **仓颉体系**：仓颉三代、五代、六代（支持五码规则、键帽字根提示与 `z` 万能反查）。
3. **Micro-RWKV-7 纯神经整句解码 + 概率层一次学习 + 连续触控热区纠错**：
   - 内置 7 层 `Micro-RWKV-7`（`d=320`，ARM64 NEON 硬件向量加速推理 + `MTP-2` 双音节前瞻救回），全拼/双拼无需庞大静态词库即可完成整句解码。
   - 概率层在线个性化（`PersonalContinuations`）：手动选字或造词后立即在概率空间插值生效，一次选词即可跨全方案记住新词与专有名词，同时保留 8 步提交状态回滚环。
   - 融合 **2D 连续触点高斯似然** + **神经下一键热区先验 (`nextKeyPriors`)** + **双指换位/漏键/多键纠错** + **每键个人拇指偏移 EMA 在线校准**（限幅 `±0.20` 键宽防跑偏）。
4. **贴合苹果原生的双端纯 Geisha 壳层与后台无阻塞持久化**：
   - **`shared/` (`juxu_shared`)**：跨端模型、智能成对标点、中英/数字自动空格状态机，以及异步串行持久化的 `JuxuSession`（单激活方案词典懒加载、iOS 同 Team Keychain 5 账户 `zlib` 同步、旧版 `PrisWubi` 迁移）。
   - **`macos/`**：纯 AppKit 单行候选浮窗 `CandidatePanel`（横/竖排、深/浅色自适应）、`NSGlassEffectView` 液态玻璃模式提示 `FloatingHUD`、5 分栏偏好设置窗与 26 键触控演练台，以及按需加载的完整语音输入模块（`AVAudioEngine` + `vDSP` 11 频段频谱浮窗 `VoiceHUDPanel`、云端 BYOK、本地 Whisper / Qwen3-ASR / Apple 端侧语音、AX 上下文抓取与密码框/无痕窗口隐私拦截）。
   - **`ios-keyboard/`**：对齐 iOS 原生 4 行几何（竖屏 `273pt` / 横屏与 iPad `204pt`）、全键因果序多指 Rollover、按键放大气泡与长按派生字符、退格上滑清行与下滑撤回、全键盘长按光标触控板、剪贴板与短信验证码提取胶囊、自绘边缘渐隐候选条与折行展开候选面板。
   - **`ios-app/`**：4 分栏原生宿主应用（启用指南与多输入框实时试打区、两级输入方案与规则设置、**26 键个人触控热区偏移图**与评测统计、个人词库管理）。

## 构建与验证

```sh
make check        # 对 shared、macos、ios-keyboard、ios-app 全部 4 个包执行类型检查
make test         # 运行全部 Geisha 单元与快照对偶测试套件
make macos-app    # 编译并签名 macOS 输入法 macos/build/Juxu.app (arm64-apple-macosx14.0)
make app          # 编译 Qwen3-ASR 辅助进程与完整 macOS 输入法包 build/Juxu.app
make pkg          # 构建 macOS 向导安装包 build/Juxu-*-macOS-arm64.pkg
make install      # 安装并注册启用至 /Library/Input Methods/Juxu.app
make previews     # 渲染 macOS 2x Retina 候选窗与设置页预览图至 build/previews/
make ios-sim-app  # 编译并签名 iOS 模拟器包 ios-app/build/Juxu.app (含 JuxuKeyboard.appex)
make ios-app      # 编译 iOS 真机包 ios-app/build/Juxu-device.app (arm64-apple-ios16.0)
```

## 开源协议与词库来源

- **仓库本体源代码**：采用 **[WTFPL v2](LICENSE)** 协议。
- **第三方词库与派生词典**：`resources/dicts/` 中的二进制词典、读音表、Emoji 词表与语言模型统计由 `resources/raw-tables/` 中的第三方开源数据经 `juxu-core` 编译生成，所有原始词表及协议原文均已随仓库提供并沿用各自上游协议，详见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)：
  - **五笔 86 码表**：[rime/rime-wubi](https://github.com/rime/rime-wubi)（`LGPL-3.0`）
  - **五笔 98 码表**：[lotem/rime-wubi98](https://github.com/lotem/rime-wubi98)（`GPL-3.0`）
  - **新世纪（06）五笔码表**：[g178253/rime-wubi06](https://github.com/g178253/rime-wubi06)（`Apache-2.0`）
  - **仓颉三代 / 五代 / 六代码表**：[cangjie-system/rime-cangjie-integrated](https://github.com/cangjie-system/rime-cangjie-integrated)（`LGPL-3.0`）、[rime/rime-cangjie](https://github.com/rime/rime-cangjie)（`LGPL-3.0`）、[rime-aca/rime-cangjie6](https://github.com/rime-aca/rime-cangjie6)（`GPL-3.0`）
  - **拼音读音与规范字表**：[mozillazg/pinyin-data](https://github.com/mozillazg/pinyin-data)（`MIT`）
  - **Emoji 候选词表**：[iDvel/rime-ice](https://github.com/iDvel/rime-ice)（`GPL-3.0`）
