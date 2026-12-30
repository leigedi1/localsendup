# localsendup Windows 开发说明

基于上游提交 `0ec50e58`，沿用 1.19.2 的传输协议、平台通道和许可证。Windows 1.0.5 安装包使用独立的 Inno Setup 应用标识，默认在 %APPDATA%\localsendup 保存配置。与上游版本共用默认端口，不建议同时运行。安卓使用独立应用标识 me.wole110.localsendup。关于页面保留上游开源归属。开发版已移除捐赠入口，隐私说明随应用提供。

## 当前 Windows 开发版

开发分支可能包含尚未发布的功能。已发布版本见 [GitHub Releases](https://github.com/leigedi1/localsendup/releases)。

- 在接收页点击设备名，回车或移开焦点后保存，按 Esc 取消。侧边栏可收起，记住上一次选择。
- 在发送页打开「USB 传输」，应用会识别安卓 MTP 存储和 USB 网络连接。只有一种可用连接时自动进入，有多种时可以选择。悬停在问号上查看说明。
- 安卓直传无需网络共享。使用支持数据的 USB 线连接手机，解锁并选择「文件传输 / MTP」。打开存储目录后可以拖入或选择电脑文件，也可以勾选手机文件保存到电脑。手机无需安装客户端。传输按文件执行，重试从未完成的文件开始。当前不支持整个目录递归复制。
- MTP 复用批次内的设备连接，根据驱动建议选择缓冲区。USB 协商速率取决于当前连接，系统未报告时显示未知。传输中的平均速度按实传字节计算。Windows 互传和 iPhone 继续使用原有网络方式。
- 同账户在线连接是可选功能，需配合更新后的 Airhandup。请在两端从「发送 → 在线传输」登录相同账户。兼容的 Airhandup 在后台运行时，已登录设备可在「附近的设备」查看打洞状态。应用保存用于匹配上次账户的摘要，重新打开时仅在匹配到同一账户时恢复在线传输。停止在线传输会清除该偏好。配套服务需另行部署。

## 审查与改动

| 模块 | 审查发现 | 处理方式 |
| --- | --- | --- |
| 品牌 | 主题色会覆盖图标颜色，各页面和平台各自维护名称 | 移除主题着色，深色模式增加白色圆底。系统集成使用 `appDisplayName`，翻译通过 Slang 的 `appName` 引用名称。测试核对全部语言 |
| 设备发现 | 同一设备重复上线会重复写入收藏，扫描失败后可能无法重试 | 仅在非自定义名称变更时写入。扫描退出时清理对应网卡的状态，合并重复的分阶段扫描请求 |
| 信令 | 设备离开时会重新复制所有设备集合，还会残留空集合 | 只更新命中的集合，移除空集合，保留相同指纹下的其他连接 |
| 本地设置 | 清空操作只修改文件，下一次保存可能恢复旧数据。原迁移逻辑会递归移除旧目录 | 成功保存后再同步缓存，跳过无变化的写入。优先使用现有配置，迁移后仅移除已复制的旧配置文件 |
| Windows | 同名目录可能使 CLI 接收失败，中文路径可能导致构建脚本输出错误编码 | 保留原目录并继续查找带序号的文件名。构建工具使用 UTF-8 写入依赖路径。时间戳测试按 Windows 的 100 纳秒精度断言 |

非空的损坏配置会保留在原处并报错。请备份后修复配置文件，或将它改名后重新启动。便携模式需要在可执行文件旁保留空的或有效的 `settings.json`。运行后该文件含设备身份和个人设置，请勿随应用转发。

## 本地验证

从仓库根目录运行以下 PowerShell 命令。项目使用 Flutter 3.41.9 和 Rust 1.97.1。Windows 构建还需要 Visual Studio C++ 构建工具和插件目录链接支持。

```powershell
git -c core.longpaths=true submodule update --init --depth 1
$env:Path = "$PWD\support\submodules\flutter\bin;$env:Path"
flutter pub get --enforce-lockfile
Set-Location app
dart run slang
flutter analyze --no-pub
flutter test --no-pub
Set-Location ..
.\support\scripts\build_windows_local.ps1
cargo test --locked -p localsend --features full -p localsend-cli
```

完成首次依赖解析后，重新构建时在根目录运行 `./support/scripts/build_windows_local.ps1` 即可。脚本使用插件目录联接，并在路径含非 ASCII 字符时创建指向项目的临时目录联接 `%TEMP%\localsendup-src`。这样 Flutter 的快照生成器可以通过英文路径读取编译产物，无需移动源码。输出在 `app/build/windows/x64/runner/Release`。

首次获取依赖时，如果 Flutter 已输出 `Got dependencies!`，随后仅报 `Building with plugins requires symlink support`，且已生成 `app/.flutter-plugins-dependencies`，可以直接运行上述本地构建脚本创建目录联接。

## Windows 1.0.5 安装包

构建 Release 后，使用 Inno Setup 6 运行以下命令。输出位于仓库根目录的 `test` 目录中。

```powershell
ISCC.exe .\support\scripts\localsendup_beta.iss
```

安装器在当前用户权限下运行。首次安装推荐剩余空间大于 128 MiB、空间最多的可写非 C 盘固定磁盘。找不到时回退到当前用户目录。覆盖安装优先保留原路径。安装包不包含 MSIX 分享扩展，并保留本地 VC 运行库。

应用只注册简体中文和英文。Windows 通过 `usb_network.cpp` 获取网卡 IPv4、系统选路、NDIS 发送速率和可用的 USB 协商档位。每 4 秒检查地址变化，每约 30 秒重新查询驱动信息。发现新接口后重启设备发现。选择附近设备时实测同一设备的可用传输地址，按速度选路。开始请求、上传及重试时复核路由，不修改系统路由表。速率信息用于调整多文件并发，不等于测速结果。电脑互传需要能建立网络接口的有线设备。

## Android 与 Windows 原生 USB 测试版

Android ARM64 构建使用 JDK 17、SDK 36、NDK 27.3.13750724 和项目固定的 Flutter。按 Android 签名流程将密钥库保存在版本控制之外，在本地配置 `app/android/key.properties`。请妥善备份，后续升级需要相同签名。进入 app 执行 `flutter build apk --release --target-platform android-arm64 --build-name=1.0.5 --build-number=10017 --split-debug-info=build/symbols/android --no-pub`。

USB 配件端点通过分帧把并发流送入应用内的双向 TLS 服务。只开放设备信息、测速、准备、上传与取消请求。访问网页和控制窗口的接口不会经 USB 暴露。握手和驱动条件详见[传输说明](../../README.md)。并发流与无效帧的回归测试可在项目根目录执行 `cargo test --locked -p rust_lib_localsend_app aoa::`，物理设备测试默认跳过。要验证物理连接，请在双方关闭 Wi-Fi 和 USB 网络共享后传输测试文件，逐端核对文件长度与 SHA-256。结束后重新插线验证 MTP。

## Windows 原生传输测试

在已配置 Visual Studio 和 CMake 的终端中，从项目根目录执行以下命令。测试用内存流模拟 MTP 数据，核对往返内容、文件长度和取消操作，不依赖手机。

```powershell
cmake -S support/tests -B app/build/native_tests -G "Visual Studio 17 2022" -A x64
cmake --build app/build/native_tests --config Debug
ctest --test-dir app/build/native_tests -C Debug --output-on-failure
```

## 图标维护

平台图标已随源码保存。需要调整形状时，修改 `support/scripts/generate_icons.cjs` 并从仓库根目录运行以下命令。脚本按原尺寸生成各平台的 PNG、ICO、ICNS 和电视横幅。普通编译不依赖 Node.js。

```powershell
npm install --prefix "$env:TEMP\localsendup-icons" sharp@0.35.6
$env:NODE_PATH = "$env:TEMP\localsendup-icons\node_modules"
node support/scripts/generate_icons.cjs
```

## 发布更新

1. 同步修改客户端版本、构建号和安装器版本。首个 Windows 测试版 `0.0.1+1` 按 `0.0.1-beta` 比较。后续预发布版本使用语义化版本，如 `0.0.3-beta.1`，并核对安装后客户端读取的版本。
2. 完成构建和验证后，在 [Releases](https://github.com/leigedi1/localsendup/releases) 创建相应的版本。建议正式版使用 `v0.0.2`，测试版使用 `v0.0.3-beta.1` 并勾选预发布。上传匹配的安装包和 SHA-256 校验文件后再发布。
3. 在应用的关于页点击检查更新。应用会从最近 100 个公开发布项中按版本号选择适用版本。草稿、无效标签和旧版本不会提示更新。发现新版后，点击「下载更新」可在应用内下载并核对 SHA-256。请先结束正在进行的传输，再点击「立即安装」。安装包文件名须为 `localsendup-<版本号>-windows-x64-setup.exe`，不含标签前缀 v。需要 GitHub 返回安装包的字节数和 SHA-256 摘要。

### 安卓在线传输网关

安卓端通过官网 HTTPS 网关访问账户和设备发现服务。首次从直连账户接口升级时请重新登录。启用在线传输后获取打洞节点、证书指纹和设备绑定的短期凭证，在线传输无需在 APK 中内置这些值。连接时客户端仍然可以看到节点地址。旧版桌面端继续由 Airhandup 提供服务。

正式包构建完成后，使用 `python support/scripts/check_android_release.py <APK路径>` 检查解压后的内容。该检查只在本地读取未入库的旧连接参数进行对照，不参与客户端构建。请勿上传配置文件或带有真实地址的调试输出。
