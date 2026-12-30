# localsendup

[下载与更新](https://github.com/leigedi1/localsendup/releases) · [Windows 构建说明](support/readme/LOCALSENDUP_ZH.md) · [反馈问题](https://github.com/leigedi1/localsendup/issues) · [Apache 2.0](LICENSE)

**localsendup** 是基于 [LocalSend](https://github.com/localsend/localsend/tree/0ec50e58) 的独立文件传输项目，当前重点开发 Windows 桌面端和 Android 客户端。提供简体中文和英文界面。

## 传输方式

| 场景 | 使用方式 |
| --- | --- |
| 局域网传输 | 在同一网络打开应用，通过「发送」选择文件和接收设备。无需账户。 |
| Windows 与安卓手机 | 用支持数据传输的 USB 线连接，解锁手机并选择「文件传输 / MTP」。在电脑上打开「发送 → USB 传输」，无需开启 USB 网络共享。 |
| Windows 电脑有线互传 | 使用能建立网络接口的 USB4、雷电或桥接设备。普通 USB 充电线无法在两台电脑之间建立网络。 |
| 同账户在线直连 | 需要两端运行支持文件直连接口的 Airhandup 及配套账户服务。此功能仍在联调。 |

接收页可直接编辑设备名称。点击侧栏顶部铭牌可折叠或展开。侧栏底部的设置按功能分类，支持黑白主题和自定义字体颜色。发送页的「USB 传输」自动识别安卓 MTP 和 USB 网络连接。如果有多个可用连接，可以手动选择。局域网、USB 网络和安卓 MTP 均可独立使用。

## 高速直传（测试版）

两端运行支持高速直传的版本并保持 HTTPS 开启。在安卓「发送 → 高速直传」可查看连接说明并打开系统设置。

- **原生 USB（实验性）**　两端打开应用，Windows 在「发送 → USB 传输」中识别兼容接口。首次选择「连接」，在安卓端同意 USB 配件访问。成功后会在电脑上记住设备标识摘要，后续插线自动尝试重连。可在连接卡片关闭自动重连。连接后在「附近的设备」选择对方。
- **兼容条件**　安卓需支持 AOA。Windows 需要能发起握手的空闲 WinUSB 接口，且手机切换配件模式后仍需有可用的 WinUSB 配件驱动。当前握手实现识别 Android 调试接口的 USB 类描述符，部分设备仅启用 USB 调试后才会暴露此接口。应用本身不执行 ADB 命令。Windows 安装器和 USB 连接页提供可选的配件驱动安装，需确认系统提权请求。若切换后 Windows 在设备管理器中报告错误代码 28，说明配件接口缺少驱动，即使调试接口正常也无法直传。请勿替换 MTP 或调试接口的驱动。没有兼容接口时可继续使用 MTP 和无线方式。
- **切换模式**　原生 USB 无需共享网络。进入 AOA 会断开 MTP，请先完成正在进行的传输。需要恢复 MTP 时，关闭自动重连或退出电脑端，重新插线并选择「文件传输」。
- **USB 网络**　用数据线连接 Windows，在手机开启 USB 网络共享。部分系统会同时把移动数据共享给电脑，请留意电脑的其他网络流量。
- **Wi-Fi**　连接同一局域网，或让电脑连接手机热点。两端必须能相互访问。
- **自动选路**　在「附近的设备」选择接收方。发现多条线路或单个文件达到 4 MiB 时，发送端用合成数据测试最多 4 个已发现的 HTTPS 地址，每条线路 512 KiB。发送前选取测得最快的可用线路。手动选择 USB 网络时保持指定线路。MTP 独立使用，不参与测速。
- **分块与续传**　双方协商成功后，达到 4 MiB 的文件按 1 MiB 分块，最多三路并发。短暂故障会自动重试。长时间中断后重新发送同一文件，接收方再次同意后逐块核对 SHA-256，只复用匹配的数据。后台不会自行发起新会话。
- **临时存储**　接收端会尽量缓存文件开头最多 2 GiB，成功后清理。中断后超过 24 小时的缓存不再复用，下次接收分块文件时清理。空间不足、缓存被清理或设备身份变化时，可能需要完整重传。

旧版客户端仍可使用普通传输。测速反映当时的网络吞吐量，实际速度还受接口、存储、系统负载和无线信号影响。

## 版本更新

Windows 和 Android 可在「设置 → 关于 localsendup → 检查更新」中读取本仓库的 [GitHub Releases](https://github.com/leigedi1/localsendup/releases) 和[官网镜像](https://local.wole110.me/)。发现新版后，点击「下载更新」可在应用内下载并核对 SHA-256。请先结束正在进行的传输，再点击「立即安装」。

正式版仅提示正式更新，测试版也可发现预发布版本。源码提交和单独创建的 Git 标签不会触发更新提示。安装包以发布页的附件为准。

## 开发

使用项目固定的 Flutter SDK 及 Rust 工具链。依赖安装、构建、测试和 USB 连接说明见 [Windows 开发文档](support/readme/LOCALSENDUP_ZH.md)。

## 许可证与致谢

本项目沿用 [Apache License 2.0](LICENSE)，保留 LocalSend 原作者及贡献者的版权声明。上游项目的历史发行记录和构建脚本仅供参考。

---

**English** · An independent fork of LocalSend for Windows and Android. Share files over a local network, use supported USB network links, or transfer files directly to and from Android via MTP. Optional online transfers require a compatible Airhandup service. Visit [Releases](https://github.com/leigedi1/localsendup/releases) for published builds.
