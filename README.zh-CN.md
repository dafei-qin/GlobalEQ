<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="GlobalEQ 图标">
</p>

<h1 align="center">GlobalEQ</h1>

<p align="center">
  轻量、原生的 macOS 全局均衡器和分应用音量控制工具。<br>
  不装内核扩展，也不装虚拟声卡驱动，基于 Core Audio Process Tap 实现。
</p>

<p align="center">
  <a href="README.md">English</a> | <b>简体中文</b>
</p>

<p align="center">
  <img alt="macOS 14.2+" src="https://img.shields.io/badge/macOS-14.2%2B-blue">
  <img alt="Swift 5.10" src="https://img.shields.io/badge/Swift-5.10-orange">
  <img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-green">
</p>

<p align="center">
  <img src="docs/screenshot-eq-zh.png" width="49%" alt="均衡器">
  <img src="docs/screenshot-mixer-zh.png" width="49%" alt="应用音量">
</p>

## 功能

**全局均衡器**

- 10 段 EQ（32 Hz 到 16 kHz，±12 dB），对 Mac 播放的所有声音生效。
- 前级增益和软限幅，提升增益时不会爆音。
- 实时显示频响曲线。
- 17 个内置预设（低音增强、人声增强、响度、摇滚、爵士、深夜模式等），自定义预设数量不限。
- 支持各种输出设备：内置扬声器、USB 解码器、AirPlay 和蓝牙耳机。可以跟随系统默认输出，也可以固定某个设备。

**分应用音量（类似 Windows 音量合成器）**

- 列出所有正在发声的应用，带应用图标。
- 每个应用可以单独调音量（0 到 150%）或静音。
- 设置按应用的 Bundle ID 记忆，应用下次发声时自动恢复。
- 浏览器渲染进程、WebKit 等子进程会自动归并到所属的主应用。

**原生、轻量**

- 纯 Swift / SwiftUI + AppKit 开发，只有一个很小的可执行文件。
- 菜单栏图标随时可用，支持开机启动。
- 界面支持英文和简体中文，默认跟随系统语言，也可以随时手动切换。
- 实时音频线程不加锁，也不分配内存。
- 所有处理都在本机实时完成，不录制、不上传任何音频。

## 系统要求

- macOS 14.2（Sonoma）或更高版本。更早的系统没有 Core Audio Process Tap 接口。
- Apple 芯片或 Intel 芯片均可。
- 从源码构建需要 Xcode 15.2+ 或 Swift 5.10 命令行工具链。

## 下载

在 [Releases](https://github.com/dafei-qin/GlobalEQ/releases) 页面下载 `GlobalEQ-<版本号>.zip`，解压后把 `GlobalEQ.app` 拖到「应用程序」文件夹。

App 只做了 ad-hoc 签名，没有经过 Apple 公证，所以第一次打开时 macOS 可能提示「无法验证开发者」。右键点击 App 选「打开」，或者在终端运行：

```bash
xattr -dr com.apple.quarantine /Applications/GlobalEQ.app
```

## 从源码构建

```bash
git clone https://github.com/dafei-qin/GlobalEQ.git
cd GlobalEQ
./build.sh
cp -R dist/GlobalEQ.app /Applications/
open /Applications/GlobalEQ.app
```

`build.sh` 会用 SwiftPM 编译 release 版本，组装成 `dist/GlobalEQ.app` 并做 ad-hoc 签名。用 `UNIVERSAL=1 ./build.sh` 可以构建同时支持 Apple 芯片和 Intel 的通用版本。

开发时也可以直接运行：

```bash
swift run -c release
```

### 首次启动

1. macOS 会请求「系统录音」权限，点「允许」。GlobalEQ 需要这个权限才能处理其他应用的声音。
2. 如果不小心拒绝了，到「系统设置 → 隐私与安全性 → 录屏与系统录音 → 仅系统录音」里打开 GlobalEQ，再重启 App。App 里的「系统录音权限…」按钮可以直接跳到这个页面。
3. 每次重新构建的 ad-hoc 签名版本，在 macOS 看来都是一个新 App，更新后可能需要重新授权。

## 使用

- 均衡器页：拖动各频段推子或选择预设。双击推子归零。点「另存为预设…」保存自己的曲线。
- 应用音量页：任意应用播放声音后会出现在列表里。拖动滑块调音量，点喇叭图标静音，点 ↺ 忘记该应用的设置。
- 输出：选「系统默认输出」跟随系统，也可以指定某个设备。
- 语言：用窗口底部的 🌐 选择器，或菜单栏菜单里的「语言」，可选「自动（跟随系统）」、English 或简体中文，切换后立即生效。
- 菜单栏：点菜单栏的推子图标可以开关均衡器、切换预设、重新打开窗口。关掉窗口后 GlobalEQ 仍在菜单栏运行，点「退出」才会完全停止。

## 工作原理

```
 各应用 ──▶ Process Tap（抓取时静音原声）──▶ 私有聚合设备
                                                   │
                                                   ▼
          分应用增益 ──▶ 混音 ──▶ 前级 ──▶ 10 段 biquad EQ ──▶ 软限幅
                                                   │
                                                   ▼
                                              真实输出设备
```

1. Process Tap：GlobalEQ 用 Core Audio 的 `CATapDescription`（macOS 14.2+）创建音频捕获，并设置 `muteBehavior = .mutedWhenTapped`，原始声音会被静音，你听到的只有处理后的信号。一个全局 tap 抓取除了被单独调节的应用以外的所有声音；每个被调节的应用各有一个 tap，以便单独施加音量。
2. 聚合设备：所有 tap 和真实输出设备组合成一个带漂移补偿的私有聚合设备。一个 IOProc 读取全部 tap 数据流，处理后写入输出设备。
3. DSP：每路 tap 先乘以对应应用的增益再混音，混音结果依次经过前级、10 个 RBJ 峰值 biquad 滤波器（转置直接 II 型，双精度，Q ≈ 1.41）和 `tanh` 软限幅。增益变化会做平滑，避免咔哒声。
4. 实时安全：音频回调里不分配内存、不阻塞，参数通过 `os_unfair_lock_trylock` 交接。
5. 设备切换：GlobalEQ 监听默认输出和设备列表的变化，插拔耳机等情况下会自动重建链路。同时会关闭输出设备自带的输入流，避免蓝牙耳机切到低音质的通话模式，保持高音质的 A2DP 模式。

## 项目结构

```
Sources/GlobalEQ/
├── GlobalEQApp.swift       App 入口、窗口、主菜单和菜单栏图标
├── Views.swift             主窗口界面、EQ 推子和频响曲线
├── MixerView.swift         分应用音量界面
├── EQModel.swift           状态、持久化、预设和音频引擎调度
├── AudioEngine.swift       Process Tap、聚合设备和 IOProc
├── EQProcessor.swift       实时 DSP（biquad、混音、限幅）
├── AppVolume.swift         发声进程识别和应用归并
├── CoreAudioHelpers.swift  Core Audio 属性读取和监听
├── L10n.swift              英文 / 简体中文文案和语言切换
└── Presets.swift           内置预设
Resources/                  Info.plist、本地化 InfoPlist.strings 和 App 图标
scripts/                    图标生成脚本
build.sh                    构建打包脚本
```

### 重新生成图标

```bash
swift scripts/draw_minimal_icon.swift light Resources/icon_source.png   # 或 dark
./scripts/make_icon.sh
```

`make_icon.sh` 会把 `Resources/icon_source.png` 裁成 macOS 图标外形，生成 `AppIcon.png` 和 `AppIcon.icns`。其他风格的图标原图放在 `Resources/icon_variants/`。

### 添加新语言

界面文案在 `Sources/GlobalEQ/L10n.swift` 里，以英文原文为键，缺少翻译时自动回退到英文。添加新语言需要三步：在 `AppLanguage` 里加一个选项，加一份翻译字典，再加一个对应的 `Resources/<语言>.lproj/InfoPlist.strings`，用于系统权限弹窗的说明文字。

## 设置存储

偏好设置保存在 `UserDefaults` 的 `com.globaleq.app` 域下。要清空所有设置：

```bash
defaults delete com.globaleq.app
```

## 已知限制

- 需要 macOS 14.2+，不支持更早的系统。
- 按立体声处理，多声道（5.1/7.1）内容会被混成双声道。
- 以独占（hog）模式占用设备的应用会绕过捕获。
- 增益提升超过 0 dB 时依赖软限幅，如果听到压缩感，把前级往下拉。

## 致谢

参考了 [eqMac](https://github.com/bitgapp/eqMac)、[SoundSource](https://rogueamoeba.com/soundsource/) 和 [AudioCap](https://github.com/insidegui/AudioCap)，其中 AudioCap 是学习 Process Tap 接口的很好的参考。

## 许可证

[MIT](LICENSE) © 2026 Dafei Qin
