# localsendup

[下载与更新](https://github.com/leigedi1/localsendup/releases) · [Windows 构建说明](support/readme/LOCALSENDUP_ZH.md) · [反馈问题](https://github.com/leigedi1/localsendup/issues) · [Apache 2.0](LICENSE)

**localsendup** 是基于 [LocalSend](https://github.com/localsend/localsend/tree/0ec50e58) 的独立文件传输项目，当前重点开发 Windows 桌面端。提供简体中文和英文界面。

## 传输方式

| 场景 | 使用方式 |
| --- | --- |
| 局域网传输 | 在同一网络打开应用，通过「发送」选择文件和接收设备。无需账户。 |
| Windows 与安卓手机 | 用支持数据传输的 USB 线连接，解锁手机并选择「文件传输 / MTP」。在电脑上打开「发送 → USB 传输」，无需开启 USB 网络共享。 |
| Windows 电脑有线互传 | 使用能建立网络接口的 USB4、雷电或桥接设备。普通 USB 充电线无法在两台电脑之间建立网络。 |
| 同账户在线直连 | 需要两端运行支持文件直连接口的 Airhandup 及配套账户服务。此功能仍在联调。 |

接收页可直接编辑设备名称。点击侧栏顶部铭牌可折叠或展开。侧栏底部的设置按功能分类，支持黑白主题和自定义字体颜色。发送页的「USB 传输」自动识别安卓 MTP 和 USB 网络连接。如果有多个可用连接，可以手动选择。局域网、USB 网络和安卓 MTP 均可独立使用。

## 版本更新

Windows 开发版在「设置 → 关于 localsendup → 检查更新」中读取本仓库的 [GitHub Releases](https://github.com/leigedi1/localsendup/releases)。发现新版后，点击「下载更新」可在应用内下载并核对 SHA-256。请先结束正在进行的传输，再点击「立即安装」。

正式版仅提示正式更新，测试版也可发现预发布版本。源码提交和单独创建的 Git 标签不会触发更新提示。安装包以发布页的附件为准。

## 开发

使用项目固定的 Flutter SDK 及 Rust 工具链。依赖安装、构建、测试和 USB 连接说明见 [Windows 开发文档](support/readme/LOCALSENDUP_ZH.md)。

## 许可证与致谢

本项目沿用 [Apache License 2.0](LICENSE)，保留 LocalSend 原作者及贡献者的版权声明。上游项目的历史发行记录和构建脚本仅供参考。

---

**English** · An independent Windows-focused fork of LocalSend. Share files over a local network, use supported USB network links, or transfer files directly to and from Android via MTP. Optional online transfers require a compatible Airhandup service. Visit [Releases](https://github.com/leigedi1/localsendup/releases) for published builds.
