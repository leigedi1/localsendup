///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:slang/generated.dart';
import 'strings.g.dart';

// Path: <root>
class TranslationsZhCn extends Translations with BaseTranslations<AppLocale, Translations> {
  /// You can call this constructor and build your own translation instance of this locale.
  /// Constructing via the enum [AppLocale.build] is preferred.
  TranslationsZhCn({
    Map<String, Node>? overrides,
    PluralResolver? cardinalResolver,
    PluralResolver? ordinalResolver,
    TranslationMetadata<AppLocale, Translations>? meta,
  }) : assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
       $meta =
           meta ??
           TranslationMetadata(
             locale: AppLocale.zhCn,
             overrides: overrides ?? {},
             cardinalResolver: cardinalResolver,
             ordinalResolver: ordinalResolver,
           ),
       super(cardinalResolver: cardinalResolver, ordinalResolver: ordinalResolver);

  /// Metadata for the translations of <zh-CN>.
  @override
  final TranslationMetadata<AppLocale, Translations> $meta;

  late final TranslationsZhCn _root = this; // ignore: unused_field

  @override
  TranslationsZhCn $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => TranslationsZhCn(meta: meta ?? this.$meta);

  // Translations
  @override
  String get appName => 'localsendup';
  @override
  late final _Translations$up$zh_CN up = _Translations$up$zh_CN._(_root);
  @override
  late final _Translations$usb$zh_CN usb = _Translations$usb$zh_CN._(_root);
  @override
  late final _Translations$general$zh_CN general = _Translations$general$zh_CN._(_root);
  @override
  late final _Translations$receiveTab$zh_CN receiveTab = _Translations$receiveTab$zh_CN._(_root);
  @override
  late final _Translations$sendTab$zh_CN sendTab = _Translations$sendTab$zh_CN._(_root);
  @override
  late final _Translations$settingsTab$zh_CN settingsTab = _Translations$settingsTab$zh_CN._(_root);
  @override
  late final _Translations$troubleshootPage$zh_CN troubleshootPage = _Translations$troubleshootPage$zh_CN._(_root);
  @override
  late final _Translations$networkInterfacesPage$zh_CN networkInterfacesPage = _Translations$networkInterfacesPage$zh_CN._(_root);
  @override
  late final _Translations$receiveHistoryPage$zh_CN receiveHistoryPage = _Translations$receiveHistoryPage$zh_CN._(_root);
  @override
  late final _Translations$apkPickerPage$zh_CN apkPickerPage = _Translations$apkPickerPage$zh_CN._(_root);
  @override
  late final _Translations$selectedFilesPage$zh_CN selectedFilesPage = _Translations$selectedFilesPage$zh_CN._(_root);
  @override
  late final _Translations$deviceDetailsPage$zh_CN deviceDetailsPage = _Translations$deviceDetailsPage$zh_CN._(_root);
  @override
  late final _Translations$verifyPage$zh_CN verifyPage = _Translations$verifyPage$zh_CN._(_root);
  @override
  late final _Translations$receivePage$zh_CN receivePage = _Translations$receivePage$zh_CN._(_root);
  @override
  late final _Translations$receiveOptionsPage$zh_CN receiveOptionsPage = _Translations$receiveOptionsPage$zh_CN._(_root);
  @override
  late final _Translations$sendPage$zh_CN sendPage = _Translations$sendPage$zh_CN._(_root);
  @override
  late final _Translations$progressPage$zh_CN progressPage = _Translations$progressPage$zh_CN._(_root);
  @override
  late final _Translations$webSharePage$zh_CN webSharePage = _Translations$webSharePage$zh_CN._(_root);
  @override
  late final _Translations$webReceivePage$zh_CN webReceivePage = _Translations$webReceivePage$zh_CN._(_root);
  @override
  late final _Translations$aboutPage$zh_CN aboutPage = _Translations$aboutPage$zh_CN._(_root);
  @override
  late final _Translations$donationPage$zh_CN donationPage = _Translations$donationPage$zh_CN._(_root);
  @override
  late final _Translations$changelogPage$zh_CN changelogPage = _Translations$changelogPage$zh_CN._(_root);
  @override
  late final _Translations$whatsNewPage$zh_CN whatsNewPage = _Translations$whatsNewPage$zh_CN._(_root);
  @override
  late final _Translations$aliasGenerator$zh_CN aliasGenerator = _Translations$aliasGenerator$zh_CN._(_root);
  @override
  late final _Translations$dialogs$zh_CN dialogs = _Translations$dialogs$zh_CN._(_root);
  @override
  late final _Translations$sanitization$zh_CN sanitization = _Translations$sanitization$zh_CN._(_root);
  @override
  late final _Translations$tray$zh_CN tray = _Translations$tray$zh_CN._(_root);
  @override
  late final _Translations$web$zh_CN web = _Translations$web$zh_CN._(_root);
  @override
  late final _Translations$assetPicker$zh_CN assetPicker = _Translations$assetPicker$zh_CN._(_root);
}

// Path: up
class _Translations$up$zh_CN extends Translations$up$en {
  _Translations$up$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get collapse => '收起侧栏';
  @override
  String get expand => '展开侧栏';
  @override
  String get rename => '点击修改设备名';
  @override
  String get busy => '传输或网页分享结束后再修改设备名';
  @override
  String get ready => '等待接收';
  @override
  String get local => '本机';
  @override
  String get cable => 'USB 连接';
  @override
  String get mtp => '安卓直传';
  @override
  String get mtpHelp => '用数据线连接手机，解锁后选择“文件传输 / MTP”。无需开启网络共享。';
  @override
  String get empty => '此文件夹为空';
  @override
  String get toPhone => '发到这里';
  @override
  String get fromPhone => '保存到电脑';
  @override
  String get retry => '重试失败项';
  @override
  String get failed => '传输失败';
  @override
  String get cancelled => '已取消';
  @override
  String get done => '传输完成';
  @override
  String get storage => '选择存储位置';
  @override
  String get mtpError => '无法访问设备，请解锁手机、检查 USB 授权后刷新。';
  @override
  String get mtpFiles => '将发送已选的本地文件，其他内容请通过网络发送。文件会保存到当前目录。';
  @override
  String get mtpCreate => '新建文件夹';
  @override
  String get mtpFolderName => '文件夹名称';
  @override
  String get mtpInvalid => '名称无效或已存在';
  @override
  String get mtpDelete => '删除空文件夹';
  @override
  String get mtpEmptyOnly => '仅可删除空文件夹。';
  @override
  String get mtpFolderError => '文件夹操作失败，请检查名称和手机权限。';
  @override
  String get mtpMissing => '上次使用的目录不可用，请重新选择。';
  @override
  String get mtpWaiting => '正在等待手机响应。请解锁手机并检查 USB 授权。如长时间无响应，请重新连接并选择「文件传输」。';
  @override
  String get chunked => '并行分块';
  @override
  String get nativeUsb => 'USB 原生直传';
  @override
  String get nativeReady => '已连接 · 加密直传';
  @override
  String get nativeHint => '在电脑的「USB 传输」选择原生直传，按提示允许 USB 配件访问。无需共享网络。';
  @override
  String get nativeConnect => '连接';
  @override
  String get nativeSwitch => '切换会暂时断开 MTP 和调试连接。请先完成其他传输，再在安卓端允许访问。成功后会记住本机的设备标识摘要，下次插线自动尝试。';
  @override
  String get nativeBusy => 'USB 接口正被占用，请关闭占用该接口的程序后重试。';
  @override
  String get nativeUnsupported => '未能建立原生通道。请检查两端是否在运行，或重新插线使用 MTP。';
  @override
  String get nativeDriver => '未找到可用的 WinUSB 配件驱动。请重新插线使用 MTP 或 Wi-Fi。';
  @override
  String get nativeOne => '请只连接一台用于传输的安卓设备。';
  @override
  String get nativeHttps => '请先在两端启用 HTTPS 并开启接收服务。';
  @override
  String get nativeAllow => '允许 USB 配件访问';
  @override
  String get nativeForget => '关闭自动重连';
  @override
  String get nativeWaiting => '等待安卓端确认…';
  @override
  String get nativeFallback => '需要兼容的 WinUSB 接口。也可使用 MTP 或 Wi-Fi。';
  @override
  String get nativeSaved => '已关闭自动重连';
  @override
  String get fastTitle => '高速直传';
  @override
  String get fastDetail => 'USB · Wi-Fi · 自动测速选路';
  @override
  String get measuring => '正在测试直连速度…';
  @override
  String averageSpeed({required Object speed}) => '平均 ${speed}/秒';
  @override
  String get wifiLan => 'Wi-Fi / 局域网';
  @override
  String get usbNetwork => 'USB 网络共享';
  @override
  String get fastHelp => '两端打开新版 localsendup 并启用 HTTPS。选择文件和附近设备后，程序会测试可用线路，大文件自动分块。中断后重新选择同一文件发送，接收方确认后可复用已校验的分块。';
  @override
  String get usbSetup => '用数据线连接电脑并开启 USB 网络共享，部分手机可能共享移动数据。只需免安装传输时，选择「文件传输」并在电脑使用 MTP。';
  @override
  String get wifiSetup => '两端连接同一局域网，或让电脑连接手机热点。';
  @override
  String get mtpPick => '从电脑选择文件';
  @override
  String get remaining => '预计剩余';
  @override
  String get check => '确认传输';
  @override
  String get privacyLocal => '局域网与 USB';
  @override
  String get privacyDetails =>
      '局域网发现会向同一网络广播设备名、型号、地址和设备标识。文件由你选择并直接传给接收方。USB 网络使用相同的传输协议。MTP 通过 Windows 访问你授权的便携设备，按需读取文件列表和选定文件，无需账户。上次成功传输的目录按设备保存在本机。高速直传用测试数据测量速度。中断的分块会暂存在接收端本地，成功后清理。 原生 USB 配对成功后，电脑会在本地保存设备标识摘要，供插线时自动重连。';
  @override
  String get privacyAccount =>
      '选择在线传输时，Airhandup 负责注册、认证和设备配对。localsendup 不保存账户密码或登录令牌。Airhandup 账户服务会暂存设备名、连接地址、证书指纹及在线状态，帮助同一账户的设备直连。中转服务用于获取公网地址。直连失败时不会经服务器转发文件。本机保存用于匹配上次账户的摘要，仅在同一账户下恢复已开启的在线传输。';
  @override
  String get privacyDisk => '设备身份、设置、收藏和接收记录保存在本机。清除记录不会删除已接收的文件。浏览器分享和自动接收会改变谁能访问或写入文件，请仅在可信网络开启。';
  @override
  String get storageLocal => '本地数据';
  @override
  String get about => 'localsendup 是基于 LocalSend 的独立文件传输项目。你可以在局域网内分享文件、用 USB 连接电脑，或直接管理安卓手机中的文件。在线直连由可选的 Airhandup 提供。';
  @override
  String get license => '开源许可与致谢';
  @override
  String get project => 'GitHub 项目主页';
  @override
  String get checkUpdates => '检查更新';
  @override
  String get checking => '正在检查 GitHub Releases…';
  @override
  String get currentVersion => '当前已是最新版本';
  @override
  String get noRelease => '暂未发布适用版本';
  @override
  String get checkFailed => '无法检查更新，请稍后重试';
  @override
  String get newRelease => '发现新版本';
  @override
  String get desktop => '桌面与启动';
  @override
  String get moreNetwork => '高级网络';
  @override
  String get syncAccount => '正在同步 Airhandup 登录状态…';
  @override
  String get onlineStarting => '正在连接同账户设备…';
  @override
  String get bridgePipe => '未检测到本地通信接口。请打开 Airhandup 主窗口，确认两个应用都已安装。';
  @override
  String get bridgeDenied => '本地通信被拒绝，请用同一 Windows 用户和相同权限启动两个应用。';
  @override
  String get bridgeIdentity => '无法确认 Airhandup 进程身份，请检查安装位置。';
  @override
  String get bridgeRejected => 'Airhandup 关闭了连接。请从已安装的目录启动 localsendup，确认两个应用均为最新版。';
  @override
  String get bridgeSlow => 'Airhandup 本地连接繁忙，正在重试…';
  @override
  String get bridgeReply => 'Airhandup 返回的本地消息格式不兼容，请检查两个应用版本。';
  @override
  String get invalidDevice => '无法发布此设备。请检查设备名称、接收端口和 HTTPS 设置。';
  @override
  String get accountChanged => 'Airhandup 账户已切换，请重新开启在线传输。';
  @override
  String get bridgeInternal => '本地连接初始化失败，请重试。';
  @override
  String get onlineFileService => '账户已连接，在线设备发现暂不可用，正在重试。';
  @override
  String get retryOnline => '重新连接';
  @override
  String get notRunning => 'Airhandup 未启动，请先启动 Airhandup。';
  @override
  String get peerGone => '该在线设备已离线或连接已变化，请重新选择。';
  @override
  String get getUpdate => '下载更新';
  @override
  String get installUpdate => '立即安装';
  @override
  String get downloadError => '下载或校验失败，请检查网络并重试。';
  @override
  String get updateReady => '已核对 SHA-256。请在传输结束后安装，安装期间需要关闭应用。';
  @override
  String get missingAsset => '此版本没有适用于当前平台的可验证安装包。';
  @override
  String get installPermission => '请先在系统设置中允许 localsendup 安装未知应用，返回后再点击“立即安装”。';
  @override
  String get openDownloadPage => '前往下载页';
  @override
  String get privacyUpdates => '检查更新时从 GitHub 获取版本列表。确认下载后，应用会获取安装包并核对 SHA-256。更新请求不包含设备名、账户信息或文件。';
  @override
  String get online => '在线传输';
  @override
  String get login => '登录';
  @override
  String get register => '注册';
  @override
  String get signout => '断开账户';
  @override
  String get offline => '未连接';
  @override
  String get download => '下载 Airhandup';
  @override
  String get install => '没有找到 Airhandup。前往 air.wole110.me 下载，或手动选择已安装的程序。';
  @override
  String get selectApp => '选择程序';
  @override
  String get auth => '请在 Airhandup 中登录或注册。两台设备需使用同一账户。';
  @override
  String get background => '请在两台电脑上保持 Airhandup 后台运行，并开启在线传输。';
  @override
  String get requiresTls => '请先开启接收服务和 HTTPS 加密，并关闭网页分享。';
  @override
  String get waiting => '等待同一账户的其他设备上线';
  @override
  String get punching => '正在打洞…';
  @override
  String get direct => '打洞成功 · P2P 直连';
  @override
  String get unreachable => '打洞失败，将自动重试';
  @override
  String get stop => '停止在线传输';
  @override
  String get failedAuth => '账户服务或直连服务暂不可用';
  @override
  String get connect => '开启在线传输';
  @override
  String get account => 'Airhandup 账户';
  @override
  String get back => '上一级';
  @override
  String get fontColor => '字体颜色';
  @override
  String get resetFont => '跟随主题';
  @override
  String get drop => '拖放文件到此处';
  @override
  String get scanning => '正在查找附近的设备';
  @override
  String get connectUsb => '连接设备';
  @override
  String get pickUsb => '选择设备';
  @override
  String get plugIn => '请用数据线连接设备。';
  @override
  String get deviceDetails => '设备信息';
  @override
  String get records => '接收记录';
}

// Path: usb
class _Translations$usb$zh_CN extends Translations$usb$en {
  _Translations$usb$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => 'USB 传输';
  @override
  String get offline => '未检测到可用的 USB 网络';
  @override
  String get direct => '电脑直连';
  @override
  String get phone => '手机共享';
  @override
  String get adapter => 'USB 网卡';
  @override
  String get network => '网络';
  @override
  String get manual => '输入对端 IP';
  @override
  String get refresh => '刷新';
  @override
  String get unknown => '速率未知';
  @override
  String get hint => '请输入接收端显示的 USB IPv4 地址。';
  @override
  String get invalid => '该地址不在所选 USB 网络上，请检查接收端地址。';
  @override
  String get disconnected => 'USB 连接已变化，请重新连接后重试。';
  @override
  String get guide =>
      'USB 原生直传 · 两端运行新版并启用 HTTPS。首次连接需授权，兼容设备可自动重连。无需共享网络。若电脑没有可用的 WinUSB 接口，可使用 MTP 或 Wi-Fi。\n\n安卓 · 解锁手机，选择“文件传输 / MTP”，无需开启网络共享。也支持 USB 网络共享。\n\n电脑 · 使用支持 USB4 或雷电联网的设备，或带网卡驱动的 USB 桥接线。\n\niPhone · 在电脑安装“Apple 设备”，手机信任电脑后开启个人热点。';
}

// Path: general
class _Translations$general$zh_CN extends Translations$general$en {
  _Translations$general$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get accept => '接受';
  @override
  String get accepted => '已接受';
  @override
  String get add => '添加';
  @override
  String get advanced => '高级';
  @override
  String get cancel => '取消';
  @override
  String get close => '关闭';
  @override
  String get confirm => '确认';
  @override
  String get continueStr => '继续';
  @override
  String get copy => '复制';
  @override
  String get copiedToClipboard => '已复制到剪贴板';
  @override
  String get decline => '拒绝';
  @override
  String get done => '完成';
  @override
  String get delete => '删除';
  @override
  String get edit => '编辑';
  @override
  String get error => '错误';
  @override
  String get example => '示例';
  @override
  String get files => '文件';
  @override
  String get finished => '已完成';
  @override
  String get hide => '隐藏';
  @override
  String get off => '关';
  @override
  String get offline => '离线';
  @override
  String get on => '开';
  @override
  String get online => '在线';
  @override
  String get open => '打开';
  @override
  String get queue => '队列';
  @override
  String get quickSave => '自动保存';
  @override
  String get quickSaveFromFavorites => '自动保存来自“收藏夹(白名单)”设备的文件';
  @override
  String get renamed => '重命名成功';
  @override
  String get reset => '重置';
  @override
  String get restart => '重启';
  @override
  String get settings => '设置';
  @override
  String get skipped => '已跳过';
  @override
  String get start => '开始';
  @override
  String get stop => '停止';
  @override
  String get save => '保存';
  @override
  String get unchanged => '未更改';
  @override
  String get unknown => '未知';
  @override
  String get noItemInClipboard => '剪贴板为空';
}

// Path: receiveTab
class _Translations$receiveTab$zh_CN extends Translations$receiveTab$en {
  _Translations$receiveTab$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '接收';
  @override
  late final _Translations$receiveTab$infoBox$zh_CN infoBox = _Translations$receiveTab$infoBox$zh_CN._(_root);
  @override
  late final _Translations$receiveTab$quickSave$zh_CN quickSave = _Translations$receiveTab$quickSave$zh_CN._(_root);
  @override
  String get link => '通过链接接收';
}

// Path: sendTab
class _Translations$sendTab$zh_CN extends Translations$sendTab$en {
  _Translations$sendTab$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '发送';
  @override
  late final _Translations$sendTab$selection$zh_CN selection = _Translations$sendTab$selection$zh_CN._(_root);
  @override
  late final _Translations$sendTab$picker$zh_CN picker = _Translations$sendTab$picker$zh_CN._(_root);
  @override
  String get shareIntentInfo => '你也可以通过移动设备中的“分享”功能更简单地发送文件。';
  @override
  String get nearbyDevices => '附近的设备';
  @override
  String get thisDevice => '这台设备';
  @override
  String get scan => '扫描设备';
  @override
  String get manualSending => '手动发送';
  @override
  String get sendMode => '发送模式';
  @override
  late final _Translations$sendTab$sendModes$zh_CN sendModes = _Translations$sendTab$sendModes$zh_CN._(_root);
  @override
  String get sendModeHelp => '提示';
  @override
  String get help => '请确保目标连接到同一个 Wi‑Fi 网络。';
  @override
  String get placeItems => '列出要分享的项目。';
}

// Path: settingsTab
class _Translations$settingsTab$zh_CN extends Translations$settingsTab$en {
  _Translations$settingsTab$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '设置';
  @override
  late final _Translations$settingsTab$general$zh_CN general = _Translations$settingsTab$general$zh_CN._(_root);
  @override
  late final _Translations$settingsTab$receive$zh_CN receive = _Translations$settingsTab$receive$zh_CN._(_root);
  @override
  late final _Translations$settingsTab$send$zh_CN send = _Translations$settingsTab$send$zh_CN._(_root);
  @override
  late final _Translations$settingsTab$network$zh_CN network = _Translations$settingsTab$network$zh_CN._(_root);
  @override
  late final _Translations$settingsTab$other$zh_CN other = _Translations$settingsTab$other$zh_CN._(_root);
  @override
  String get advancedSettings => '高级设置';
}

// Path: troubleshootPage
class _Translations$troubleshootPage$zh_CN extends Translations$troubleshootPage$en {
  _Translations$troubleshootPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '故障排除';
  @override
  String get subTitle => '应用没有按预期工作？您可以在这里找到常用解决方案。';
  @override
  String get solution => '解决方案：';
  @override
  String get fixButton => '自动修复';
  @override
  late final _Translations$troubleshootPage$firewall$zh_CN firewall = _Translations$troubleshootPage$firewall$zh_CN._(_root);
  @override
  late final _Translations$troubleshootPage$noDiscovery$zh_CN noDiscovery = _Translations$troubleshootPage$noDiscovery$zh_CN._(_root);
  @override
  late final _Translations$troubleshootPage$noConnection$zh_CN noConnection = _Translations$troubleshootPage$noConnection$zh_CN._(_root);
}

// Path: networkInterfacesPage
class _Translations$networkInterfacesPage$zh_CN extends Translations$networkInterfacesPage$en {
  _Translations$networkInterfacesPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '网络接口';
  @override
  String get info => '默认情况下，${_root.appName} 使用所有可用的网络接口。您可以在此处排除不需要的网络接口。您需要重新启动服务器以应用更改。';
  @override
  String get preview => '预览';
  @override
  String get whitelist => '白名单';
  @override
  String get blacklist => '黑名单';
}

// Path: receiveHistoryPage
class _Translations$receiveHistoryPage$zh_CN extends Translations$receiveHistoryPage$en {
  _Translations$receiveHistoryPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '历史';
  @override
  String get openFolder => '打开目录';
  @override
  String get deleteHistory => '删除历史记录';
  @override
  String get empty => '无历史记录。';
  @override
  late final _Translations$receiveHistoryPage$entryActions$zh_CN entryActions = _Translations$receiveHistoryPage$entryActions$zh_CN._(_root);
}

// Path: apkPickerPage
class _Translations$apkPickerPage$zh_CN extends Translations$apkPickerPage$en {
  _Translations$apkPickerPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '应用（APK）';
  @override
  String get excludeSystemApps => '排除系统应用';
  @override
  String get excludeAppsWithoutLaunchIntent => '排除无法启动的应用';
  @override
  String apps({required Object n}) => '${n} 个应用';
}

// Path: selectedFilesPage
class _Translations$selectedFilesPage$zh_CN extends Translations$selectedFilesPage$en {
  _Translations$selectedFilesPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get deleteAll => '全部删除';
}

// Path: deviceDetailsPage
class _Translations$deviceDetailsPage$zh_CN extends Translations$deviceDetailsPage$en {
  _Translations$deviceDetailsPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '设备详情';
  @override
  String get favorite => '收藏';
  @override
  String get verify => '验证';
  @override
  late final _Translations$deviceDetailsPage$info$zh_CN info = _Translations$deviceDetailsPage$info$zh_CN._(_root);
  @override
  late final _Translations$deviceDetailsPage$channels$zh_CN channels = _Translations$deviceDetailsPage$channels$zh_CN._(_root);
  @override
  late final _Translations$deviceDetailsPage$logs$zh_CN logs = _Translations$deviceDetailsPage$logs$zh_CN._(_root);
}

// Path: verifyPage
class _Translations$verifyPage$zh_CN extends Translations$verifyPage$en {
  _Translations$verifyPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '验证';
  @override
  String get icons => '图标';
  @override
  String get text => '文本';
  @override
  String get question => '在另一台设备上显示的内容相同吗？';
}

// Path: receivePage
class _Translations$receivePage$zh_CN extends Translations$receivePage$en {
  _Translations$receivePage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String subTitle({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('zh'))(
    n,
    one: '想要发送给你一个文件',
    other: '想要发送给你 ${n} 个文件',
  );
  @override
  String get subTitleMessage => '发送给你了一条消息：';
  @override
  String get subTitleLink => '发送给你了一个链接：';
  @override
  String get canceled => '发送者取消了请求。';
}

// Path: receiveOptionsPage
class _Translations$receiveOptionsPage$zh_CN extends Translations$receiveOptionsPage$en {
  _Translations$receiveOptionsPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '设置';
  @override
  String get destination => _root.settingsTab.receive.destination;
  @override
  String get appDirectory => '(${_root.appName} 文件夹)';
  @override
  String get saveToGallery => _root.settingsTab.receive.saveToGallery;
  @override
  String get saveToGalleryOff => '由于分享内容中存在文件夹，已自动关闭。';
}

// Path: sendPage
class _Translations$sendPage$zh_CN extends Translations$sendPage$en {
  _Translations$sendPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String calculatingChecksum({required Object curr, required Object n}) => '正在计算校验和（${curr} / ${n}）';
  @override
  String get waiting => '等待响应中……';
  @override
  String get rejected => '对方拒绝了请求。';
  @override
  String get tooManyAttempts => _root.web.tooManyAttempts;
  @override
  String get busy => '对方正在处理另一个请求。';
}

// Path: progressPage
class _Translations$progressPage$zh_CN extends Translations$progressPage$en {
  _Translations$progressPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get titleSending => '正在发送文件';
  @override
  String get titleReceiving => '正在接收文件';
  @override
  String get savedToGallery => '已保存到相册';
  @override
  late final _Translations$progressPage$total$zh_CN total = _Translations$progressPage$total$zh_CN._(_root);
  @override
  late final _Translations$progressPage$remainingTime$zh_CN remainingTime = _Translations$progressPage$remainingTime$zh_CN._(_root);
}

// Path: webSharePage
class _Translations$webSharePage$zh_CN extends Translations$webSharePage$en {
  _Translations$webSharePage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '分享为链接';
  @override
  String get loading => '正在启动服务器……';
  @override
  String get stopping => '正在停止服务器……';
  @override
  String get error => '在启动服务器过程中发生了错误。';
  @override
  String openLink({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('zh'))(
    n,
    one: '在浏览器中打开链接：',
    other: '在浏览器中打开其中一个链接：',
  );
  @override
  String get requests => '请求';
  @override
  String get noRequests => '尚无请求。';
  @override
  String get encryption => _root.settingsTab.network.encryption;
  @override
  String get autoAccept => '自动接受请求';
  @override
  String get requirePin => '启用 PIN 密码';
  @override
  String pinHint({required Object pin}) => 'PIN 为 “${pin}”';
  @override
  String get encryptionHint => '${_root.appName} 使用自签名证书。您需要在浏览器中允许它。';
  @override
  String pendingRequests({required Object n}) => '待处理请求：${n}';
}

// Path: webReceivePage
class _Translations$webReceivePage$zh_CN extends Translations$webReceivePage$en {
  _Translations$webReceivePage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '通过链接接收';
}

// Path: aboutPage
class _Translations$aboutPage$zh_CN extends Translations$aboutPage$en {
  _Translations$aboutPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '关于 ${_root.appName}';
  @override
  List<String> get description => [
    '${_root.appName} 是一款免费的开源应用程序，可让您通过本地网络与附近的设备安全地分享文件和信息，而无需互联网连接。',
    '本程序可在 Android、iOS、macOS、Windows 和 Linux 上使用。您可以在官方主页找到所有下载选项。',
  ];
  @override
  String get author => '作者';
  @override
  String get contributors => '贡献者';
  @override
  String get packagers => '打包者';
  @override
  String get translators => '翻译者';
}

// Path: donationPage
class _Translations$donationPage$zh_CN extends Translations$donationPage$en {
  _Translations$donationPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '捐赠';
  @override
  String get info => '${_root.appName} 免费、开源、无广告。如果您喜欢这款应用程序，可以捐款支持开发。';
  @override
  String donate({required Object amount}) => '捐款 ${amount}';
  @override
  String get thanks => '非常感谢您的支持！';
  @override
  String get restore => '恢复购买';
}

// Path: changelogPage
class _Translations$changelogPage$zh_CN extends Translations$changelogPage$en {
  _Translations$changelogPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '更新日志';
}

// Path: whatsNewPage
class _Translations$whatsNewPage$zh_CN extends Translations$whatsNewPage$en {
  _Translations$whatsNewPage$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String title({required Object version}) => '${version} 中的新增功能';
  @override
  late final _Translations$whatsNewPage$changes$zh_CN changes = _Translations$whatsNewPage$changes$zh_CN._(_root);
}

// Path: aliasGenerator
class _Translations$aliasGenerator$zh_CN extends Translations$aliasGenerator$en {
  _Translations$aliasGenerator$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  List<String> get adjectives => [
    '迷人',
    '美丽',
    '巨大',
    '明亮',
    '干净',
    '聪明',
    '帅气',
    '可爱',
    '狡猾',
    '坚定',
    '有活力',
    '高效',
    '极好',
    '快速',
    '不错',
    '新鲜',
    '好',
    '华丽',
    '伟大',
    '英俊',
    '炽热',
    '善良',
    '诚实',
    '神秘',
    '整洁',
    '开心',
    '耐心',
    '漂亮',
    '强大',
    '富有',
    '秘密',
    '聪明',
    '稳固',
    '特别',
    '战略性',
    '强大',
    '整洁',
    '智慧',
  ];
  @override
  List<String> get fruits => [
    '苹果',
    '鳄梨',
    '香蕉',
    '黑莓',
    '蓝莓',
    '西兰花',
    '胡萝卜',
    '樱桃',
    '椰子',
    '葡萄',
    '柠檬',
    '莴苣',
    '芒果',
    '甜瓜',
    '蘑菇',
    '洋葱',
    '橙子',
    '木瓜',
    '桃子',
    '梨',
    '菠萝',
    '土豆',
    '南瓜',
    '覆盆子',
    '草莓',
    '番茄',
  ];
  @override
  String combination({required Object adjective, required Object fruit}) => '${adjective}的${fruit}';
}

// Path: dialogs
class _Translations$dialogs$zh_CN extends Translations$dialogs$en {
  _Translations$dialogs$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  late final _Translations$dialogs$addFile$zh_CN addFile = _Translations$dialogs$addFile$zh_CN._(_root);
  @override
  late final _Translations$dialogs$openFile$zh_CN openFile = _Translations$dialogs$openFile$zh_CN._(_root);
  @override
  late final _Translations$dialogs$addressInput$zh_CN addressInput = _Translations$dialogs$addressInput$zh_CN._(_root);
  @override
  late final _Translations$dialogs$cancelSession$zh_CN cancelSession = _Translations$dialogs$cancelSession$zh_CN._(_root);
  @override
  late final _Translations$dialogs$cannotOpenFile$zh_CN cannotOpenFile = _Translations$dialogs$cannotOpenFile$zh_CN._(_root);
  @override
  late final _Translations$dialogs$encryptionDisabledNotice$zh_CN encryptionDisabledNotice = _Translations$dialogs$encryptionDisabledNotice$zh_CN._(
    _root,
  );
  @override
  late final _Translations$dialogs$errorDialog$zh_CN errorDialog = _Translations$dialogs$errorDialog$zh_CN._(_root);
  @override
  late final _Translations$dialogs$favoriteDialog$zh_CN favoriteDialog = _Translations$dialogs$favoriteDialog$zh_CN._(_root);
  @override
  late final _Translations$dialogs$favoriteDeleteDialog$zh_CN favoriteDeleteDialog = _Translations$dialogs$favoriteDeleteDialog$zh_CN._(_root);
  @override
  late final _Translations$dialogs$favoriteEditDialog$zh_CN favoriteEditDialog = _Translations$dialogs$favoriteEditDialog$zh_CN._(_root);
  @override
  late final _Translations$dialogs$fileInfo$zh_CN fileInfo = _Translations$dialogs$fileInfo$zh_CN._(_root);
  @override
  late final _Translations$dialogs$fileNameInput$zh_CN fileNameInput = _Translations$dialogs$fileNameInput$zh_CN._(_root);
  @override
  late final _Translations$dialogs$historyClearDialog$zh_CN historyClearDialog = _Translations$dialogs$historyClearDialog$zh_CN._(_root);
  @override
  late final _Translations$dialogs$localNetworkUnauthorized$zh_CN localNetworkUnauthorized = _Translations$dialogs$localNetworkUnauthorized$zh_CN._(
    _root,
  );
  @override
  late final _Translations$dialogs$messageInput$zh_CN messageInput = _Translations$dialogs$messageInput$zh_CN._(_root);
  @override
  late final _Translations$dialogs$noFiles$zh_CN noFiles = _Translations$dialogs$noFiles$zh_CN._(_root);
  @override
  late final _Translations$dialogs$noPermission$zh_CN noPermission = _Translations$dialogs$noPermission$zh_CN._(_root);
  @override
  late final _Translations$dialogs$notAvailableOnPlatform$zh_CN notAvailableOnPlatform = _Translations$dialogs$notAvailableOnPlatform$zh_CN._(_root);
  @override
  late final _Translations$dialogs$qr$zh_CN qr = _Translations$dialogs$qr$zh_CN._(_root);
  @override
  late final _Translations$dialogs$quickActions$zh_CN quickActions = _Translations$dialogs$quickActions$zh_CN._(_root);
  @override
  late final _Translations$dialogs$quickSaveNotice$zh_CN quickSaveNotice = _Translations$dialogs$quickSaveNotice$zh_CN._(_root);
  @override
  late final _Translations$dialogs$quickSaveFromFavoritesNotice$zh_CN quickSaveFromFavoritesNotice =
      _Translations$dialogs$quickSaveFromFavoritesNotice$zh_CN._(_root);
  @override
  late final _Translations$dialogs$pin$zh_CN pin = _Translations$dialogs$pin$zh_CN._(_root);
  @override
  late final _Translations$dialogs$sendModeHelp$zh_CN sendModeHelp = _Translations$dialogs$sendModeHelp$zh_CN._(_root);
  @override
  late final _Translations$dialogs$zoom$zh_CN zoom = _Translations$dialogs$zoom$zh_CN._(_root);
}

// Path: sanitization
class _Translations$sanitization$zh_CN extends Translations$sanitization$en {
  _Translations$sanitization$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get empty => '文件名不能为空';
  @override
  String get invalid => '文件名包含无效字符';
}

// Path: tray
class _Translations$tray$zh_CN extends Translations$tray$en {
  _Translations$tray$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get open => _root.general.open;
  @override
  String get close => '退出 ${_root.appName}';
  @override
  String get closeWindows => '退出';
}

// Path: web
class _Translations$web$zh_CN extends Translations$web$en {
  _Translations$web$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get waiting => _root.sendPage.waiting;
  @override
  String get enterPin => '输入 PIN';
  @override
  String get invalidPin => 'PIN 无效';
  @override
  String get tooManyAttempts => '尝试次数过多';
  @override
  String get rejected => '已拒绝';
  @override
  String get files => '文件';
  @override
  String get fileName => '文件名';
  @override
  String get size => '大小';
}

// Path: assetPicker
class _Translations$assetPicker$zh_CN extends Translations$assetPicker$en {
  _Translations$assetPicker$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get confirm => '确认';
  @override
  String get cancel => '取消';
  @override
  String get edit => '编辑';
  @override
  String get gifIndicator => 'GIF';
  @override
  String get loadFailed => '加载失败';
  @override
  String get original => '原文件';
  @override
  String get preview => '预览';
  @override
  String get select => '选择';
  @override
  String get emptyList => '列表为空';
  @override
  String get unSupportedAssetType => '不支持该文件格式';
  @override
  String get unableToAccessAll => '无法访问设备上的所有文件';
  @override
  String get viewingLimitedAssetsTip => '应用程序仅能查看您允许的文件和相册。';
  @override
  String get changeAccessibleLimitedAssets => '点击以更改可访问文件范围';
  @override
  String get accessAllTip => '应用程序只能访问设备上的部分文件，请转到系统设置并允许该应用访问设备上的所有媒体文件。';
  @override
  String get goToSystemSettings => '转到系统设置';
  @override
  String get accessLimitedAssets => '继续受限访问';
  @override
  String get accessiblePathName => '可访问的文件';
  @override
  String get sTypeAudioLabel => '音频';
  @override
  String get sTypeImageLabel => '图片';
  @override
  String get sTypeVideoLabel => '视频';
  @override
  String get sTypeOtherLabel => '其他媒体文件';
  @override
  String get sActionPlayHint => '播放';
  @override
  String get sActionPreviewHint => '预览';
  @override
  String get sActionSelectHint => '选择';
  @override
  String get sActionSwitchPathLabel => '更改路径';
  @override
  String get sActionUseCameraHint => '使用摄像头';
  @override
  String get sNameDurationLabel => '时长';
  @override
  String get sUnitAssetCountLabel => '计数';
}

// Path: receiveTab.infoBox
class _Translations$receiveTab$infoBox$zh_CN extends Translations$receiveTab$infoBox$en {
  _Translations$receiveTab$infoBox$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get ip => 'IP：';
  @override
  String get port => '端口：';
  @override
  String get alias => '设备名称：';
}

// Path: receiveTab.quickSave
class _Translations$receiveTab$quickSave$zh_CN extends Translations$receiveTab$quickSave$en {
  _Translations$receiveTab$quickSave$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get off => _root.general.off;
  @override
  String get favorites => '收藏夹';
  @override
  String get on => _root.general.on;
}

// Path: sendTab.selection
class _Translations$sendTab$selection$zh_CN extends Translations$sendTab$selection$en {
  _Translations$sendTab$selection$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '选择';
  @override
  String files({required Object files}) => '文件：${files}';
  @override
  String size({required Object size}) => '大小：${size}';
}

// Path: sendTab.picker
class _Translations$sendTab$picker$zh_CN extends Translations$sendTab$picker$en {
  _Translations$sendTab$picker$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get file => '文件';
  @override
  String get folder => '文件夹';
  @override
  String get media => '媒体';
  @override
  String get text => '文本';
  @override
  String get app => '应用';
  @override
  String get clipboard => '剪贴板';
}

// Path: sendTab.sendModes
class _Translations$sendTab$sendModes$zh_CN extends Translations$sendTab$sendModes$en {
  _Translations$sendTab$sendModes$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get single => '一个接收者';
  @override
  String get multiple => '多个接收者';
  @override
  String get link => '通过链接分享';
}

// Path: settingsTab.general
class _Translations$settingsTab$general$zh_CN extends Translations$settingsTab$general$en {
  _Translations$settingsTab$general$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '通用';
  @override
  String get brightness => '主题';
  @override
  late final _Translations$settingsTab$general$brightnessOptions$zh_CN brightnessOptions =
      _Translations$settingsTab$general$brightnessOptions$zh_CN._(_root);
  @override
  String get color => '颜色';
  @override
  late final _Translations$settingsTab$general$colorOptions$zh_CN colorOptions = _Translations$settingsTab$general$colorOptions$zh_CN._(_root);
  @override
  String get language => '语言';
  @override
  late final _Translations$settingsTab$general$languageOptions$zh_CN languageOptions = _Translations$settingsTab$general$languageOptions$zh_CN._(
    _root,
  );
  @override
  String get saveWindowPlacement => '退出时保存窗口位置';
  @override
  String get saveWindowPlacementWindows => '退出时保存窗口位置';
  @override
  String get alwaysOnTop => '窗口置顶';
  @override
  String get alwaysOnTopUnavailable => 'Wayland 下不支持';
  @override
  String get minimizeToTray => '关闭时最小化到系统托盘';
  @override
  String get launchAtStartup => '登录系统后自动启动程序';
  @override
  String get launchMinimized => '自动启动时隐藏窗口';
  @override
  String get showInContextMenu => '在“发送到...”文件菜单中显示 ${_root.appName}';
  @override
  String get softwareRendering => '软件渲染';
  @override
  String get softwareRenderingDescription => '如果窗口一直空白、显示异常或启动时闪退，请启用此项。重启后生效。';
  @override
  String get animations => '动画效果';
}

// Path: settingsTab.receive
class _Translations$settingsTab$receive$zh_CN extends Translations$settingsTab$receive$en {
  _Translations$settingsTab$receive$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '接收';
  @override
  String get quickSave => _root.general.quickSave;
  @override
  String get quickSaveFromFavorites => _root.general.quickSaveFromFavorites;
  @override
  String get requirePin => _root.webSharePage.requirePin;
  @override
  String get autoFinish => '自动完成传输任务';
  @override
  String get destination => '保存目录';
  @override
  String get downloads => '(下载)';
  @override
  String get saveToGallery => '保存到相册';
  @override
  String get saveToHistory => '保存到历史记录';
  @override
  String get verifyChecksums => '接收文件时验证校验和';
}

// Path: settingsTab.send
class _Translations$settingsTab$send$zh_CN extends Translations$settingsTab$send$en {
  _Translations$settingsTab$send$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '发送';
  @override
  String get shareViaLinkAutoAccept => '通过链接分享：自动同意接收请求';
  @override
  String get createChecksums => '发送文件时创建校验和';
}

// Path: settingsTab.network
class _Translations$settingsTab$network$zh_CN extends Translations$settingsTab$network$en {
  _Translations$settingsTab$network$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '网络';
  @override
  String get needRestart => '重启服务器后生效！';
  @override
  String get server => '服务器';
  @override
  String get alias => '设备名称';
  @override
  String get deviceType => '设备类型';
  @override
  String get deviceModel => '设备型号';
  @override
  String get port => '端口';
  @override
  String get network => '网络';
  @override
  late final _Translations$settingsTab$network$networkOptions$zh_CN networkOptions = _Translations$settingsTab$network$networkOptions$zh_CN._(_root);
  @override
  String get discoveryTimeout => '搜索设备超时';
  @override
  String get useSystemName => '使用系统名称';
  @override
  String get generateRandomAlias => '生成随机昵称';
  @override
  String portWarning({required Object defaultPort}) => '由于正在使用自定义端口，你可能不会被其他设备检测到。（默认端口：${defaultPort}）';
  @override
  String get encryption => '加密';
  @override
  String get multicastGroup => '多播';
  @override
  String multicastGroupWarning({required Object defaultMulticast}) => '由于正在使用自定义多播地址，你可能不会被其他设备检测到。（默认地址：${defaultMulticast}）';
}

// Path: settingsTab.other
class _Translations$settingsTab$other$zh_CN extends Translations$settingsTab$other$en {
  _Translations$settingsTab$other$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '其他';
  @override
  String get support => '支持 ${_root.appName}';
  @override
  String get donate => '捐赠';
  @override
  String get privacyPolicy => '隐私政策';
  @override
  String get termsOfUse => '使用条款';
}

// Path: troubleshootPage.firewall
class _Translations$troubleshootPage$firewall$zh_CN extends Translations$troubleshootPage$firewall$en {
  _Translations$troubleshootPage$firewall$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get symptom => '此设备可以发送文件至其他设备，但其它设备无法发送文件到此设备。';
  @override
  String solution({required Object port}) => '这最可能是由防火墙规则设定引起的。你可以通过在端口 ${port} 上允许（UDP 和 TCP 的）传入请求来解决这个问题。';
  @override
  String get openFirewall => '打开防火墙';
}

// Path: troubleshootPage.noDiscovery
class _Translations$troubleshootPage$noDiscovery$zh_CN extends Translations$troubleshootPage$noDiscovery$en {
  _Translations$troubleshootPage$noDiscovery$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get symptom => '此设备未能发现其他设备。';
  @override
  String get solution => '确保所有设备都处于同一个 Wi‑Fi 网络上，且共享相同的网络配置（端口、多播地址、加密选项）。您可以尝试手动输入目标设备的 IP 地址。如果起到了效果，请考虑将此设备添加到收藏夹中，以便将来可以自动发现。';
}

// Path: troubleshootPage.noConnection
class _Translations$troubleshootPage$noConnection$zh_CN extends Translations$troubleshootPage$noConnection$en {
  _Translations$troubleshootPage$noConnection$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get symptom => '双方设备均无法发现对方或者分享文件。';
  @override
  String get solution => '当问题发生在双方设备上时，请先确认双方设备处于同一个 Wi‑Fi 网络上，且共享相同的网络配置（端口、多播地址、加密选项）。若因 Wi‑Fi 不允许参与者间通信，那么请在路由器中关闭“接入点(AP)隔离”选项。';
}

// Path: receiveHistoryPage.entryActions
class _Translations$receiveHistoryPage$entryActions$zh_CN extends Translations$receiveHistoryPage$entryActions$en {
  _Translations$receiveHistoryPage$entryActions$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get open => '打开文件';
  @override
  String get showInFolder => '在文件管理器中显示';
  @override
  String get info => '信息';
  @override
  String get deleteFromHistory => '从历史记录中删除';
}

// Path: deviceDetailsPage.info
class _Translations$deviceDetailsPage$info$zh_CN extends Translations$deviceDetailsPage$info$en {
  _Translations$deviceDetailsPage$info$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get name => '名称';
  @override
  String get version => '版本';
  @override
  String protocol({required Object version}) => '协议 v${version}';
}

// Path: deviceDetailsPage.channels
class _Translations$deviceDetailsPage$channels$zh_CN extends Translations$deviceDetailsPage$channels$en {
  _Translations$deviceDetailsPage$channels$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '通道';
  @override
  String get you => '你';
  @override
  String get outgoing => '出站';
  @override
  String get incoming => '入站';
  @override
  String get works => '正常';
  @override
  String get notTested => '未测试';
  @override
  String get failed => '失败';
  @override
  String get notSeen => '未收到';
}

// Path: deviceDetailsPage.logs
class _Translations$deviceDetailsPage$logs$zh_CN extends Translations$deviceDetailsPage$logs$en {
  _Translations$deviceDetailsPage$logs$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '日志';
  @override
  String get empty => '没有可用的日志。';
  @override
  String outbound({required Object protocol, required Object host}) => '已通过 ${protocol}（${host}）连接';
  @override
  String outboundFailed({required Object protocol, required Object host, required Object error}) => '无法通过 ${protocol}（${host}）连接：${error}';
  @override
  String inbound({required Object protocol, required Object host}) => '对方已通过 ${protocol}（${host}）连接到本机';
  @override
  String multicastInbound({required Object host}) => '收到多播通告（${host}）';
}

// Path: progressPage.total
class _Translations$progressPage$total$zh_CN extends Translations$progressPage$total$en {
  _Translations$progressPage$total$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  late final _Translations$progressPage$total$title$zh_CN title = _Translations$progressPage$total$title$zh_CN._(_root);
  @override
  String count({required Object curr, required Object n}) => '文件：${curr} / ${n}';
  @override
  String size({required Object curr, required Object n}) => '大小：${curr} / ${n}';
  @override
  String speed({required Object speed}) => '速度：${speed}/s';
}

// Path: progressPage.remainingTime
class _Translations$progressPage$remainingTime$zh_CN extends Translations$progressPage$remainingTime$en {
  _Translations$progressPage$remainingTime$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String minutesUnit({required num m}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('zh'))(
    m,
    other: '${m}分钟',
  );
  @override
  String hoursUnit({required num h}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('zh'))(
    h,
    other: '${h}小时',
  );
  @override
  String minutes({required Object m, required Object ss}) => '${m}:${ss}';
  @override
  String hours({required num h, required num m}) =>
      '${_root.progressPage.remainingTime.hoursUnit(h: h)} ${_root.progressPage.remainingTime.minutesUnit(m: m)}';
}

// Path: whatsNewPage.changes
class _Translations$whatsNewPage$changes$zh_CN extends Translations$whatsNewPage$changes$en {
  _Translations$whatsNewPage$changes$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  late final _Translations$whatsNewPage$changes$v1_18_0$zh_CN v1_18_0 = _Translations$whatsNewPage$changes$v1_18_0$zh_CN._(_root);
}

// Path: dialogs.addFile
class _Translations$dialogs$addFile$zh_CN extends Translations$dialogs$addFile$en {
  _Translations$dialogs$addFile$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '添加文件';
  @override
  String get content => '你想添加什么文件？';
}

// Path: dialogs.openFile
class _Translations$dialogs$openFile$zh_CN extends Translations$dialogs$openFile$en {
  _Translations$dialogs$openFile$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '打开文件';
  @override
  String get content => '您是否要打开接收的文件？';
}

// Path: dialogs.addressInput
class _Translations$dialogs$addressInput$zh_CN extends Translations$dialogs$addressInput$en {
  _Translations$dialogs$addressInput$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入地址';
  @override
  String get hashtag => '标签';
  @override
  String get ip => 'IP 地址';
  @override
  String get recentlyUsed => '最近使用： ';
}

// Path: dialogs.cancelSession
class _Translations$dialogs$cancelSession$zh_CN extends Translations$dialogs$cancelSession$en {
  _Translations$dialogs$cancelSession$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '取消文件传输';
  @override
  String get content => '要取消文件传输吗？';
}

// Path: dialogs.cannotOpenFile
class _Translations$dialogs$cannotOpenFile$zh_CN extends Translations$dialogs$cannotOpenFile$en {
  _Translations$dialogs$cannotOpenFile$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '无法打开文件';
  @override
  String content({required Object file}) => '无法打开 “${file}”。这个文件是否已被移动、重命名或删除？';
}

// Path: dialogs.encryptionDisabledNotice
class _Translations$dialogs$encryptionDisabledNotice$zh_CN extends Translations$dialogs$encryptionDisabledNotice$en {
  _Translations$dialogs$encryptionDisabledNotice$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '加密已关闭';
  @override
  String get content => '正在通过未加密的 HTTP 协议连接。要使用 HTTPS 协议，请开启加密选项。';
}

// Path: dialogs.errorDialog
class _Translations$dialogs$errorDialog$zh_CN extends Translations$dialogs$errorDialog$en {
  _Translations$dialogs$errorDialog$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.general.error;
}

// Path: dialogs.favoriteDialog
class _Translations$dialogs$favoriteDialog$zh_CN extends Translations$dialogs$favoriteDialog$en {
  _Translations$dialogs$favoriteDialog$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '收藏夹';
  @override
  String get noFavorites => '还没有收藏的设备。';
  @override
  String get addFavorite => '新建';
}

// Path: dialogs.favoriteDeleteDialog
class _Translations$dialogs$favoriteDeleteDialog$zh_CN extends Translations$dialogs$favoriteDeleteDialog$en {
  _Translations$dialogs$favoriteDeleteDialog$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '删除收藏';
  @override
  String content({required Object name}) => '确定要取消收藏 “${name}” 吗?';
}

// Path: dialogs.favoriteEditDialog
class _Translations$dialogs$favoriteEditDialog$zh_CN extends Translations$dialogs$favoriteEditDialog$en {
  _Translations$dialogs$favoriteEditDialog$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get titleAdd => '添加到收藏夹';
  @override
  String get titleEdit => '设置';
  @override
  String get name => '名称';
  @override
  String get auto => '(自动)';
  @override
  String get ip => 'IP 地址';
  @override
  String get port => '端口';
  @override
  String get invalidPort => '请输入 1 到 65535 之间的整数。';
}

// Path: dialogs.fileInfo
class _Translations$dialogs$fileInfo$zh_CN extends Translations$dialogs$fileInfo$en {
  _Translations$dialogs$fileInfo$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '文件信息';
  @override
  String get fileName => '文件名：';
  @override
  String get path => '路径：';
  @override
  String get size => '大小：';
  @override
  String get sender => '发送者：';
  @override
  String get time => '时间：';
}

// Path: dialogs.fileNameInput
class _Translations$dialogs$fileNameInput$zh_CN extends Translations$dialogs$fileNameInput$en {
  _Translations$dialogs$fileNameInput$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入文件名';
  @override
  String original({required Object original}) => '原名：${original}';
}

// Path: dialogs.historyClearDialog
class _Translations$dialogs$historyClearDialog$zh_CN extends Translations$dialogs$historyClearDialog$en {
  _Translations$dialogs$historyClearDialog$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '清空历史记录';
  @override
  String get content => '确定要清空全部历史记录吗？';
}

// Path: dialogs.localNetworkUnauthorized
class _Translations$dialogs$localNetworkUnauthorized$zh_CN extends Translations$dialogs$localNetworkUnauthorized$en {
  _Translations$dialogs$localNetworkUnauthorized$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.dialogs.noPermission.title;
  @override
  String get description => '${_root.appName} 在没有扫描本地网络的权限的情况下无法找到其他设备。请在设置中授予此权限。';
  @override
  String get gotoSettings => '设置';
}

// Path: dialogs.messageInput
class _Translations$dialogs$messageInput$zh_CN extends Translations$dialogs$messageInput$en {
  _Translations$dialogs$messageInput$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入消息';
  @override
  String get multiline => '多行';
}

// Path: dialogs.noFiles
class _Translations$dialogs$noFiles$zh_CN extends Translations$dialogs$noFiles$en {
  _Translations$dialogs$noFiles$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '未选择文件';
  @override
  String get content => '请至少选择一个文件。';
}

// Path: dialogs.noPermission
class _Translations$dialogs$noPermission$zh_CN extends Translations$dialogs$noPermission$en {
  _Translations$dialogs$noPermission$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '没有权限';
  @override
  String get content => '您尚未授予必要的权限。请在设置中授予权限。';
}

// Path: dialogs.notAvailableOnPlatform
class _Translations$dialogs$notAvailableOnPlatform$zh_CN extends Translations$dialogs$notAvailableOnPlatform$en {
  _Translations$dialogs$notAvailableOnPlatform$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '不可用';
  @override
  String get content => '此功能只在以下平台可用：';
}

// Path: dialogs.qr
class _Translations$dialogs$qr$zh_CN extends Translations$dialogs$qr$en {
  _Translations$dialogs$qr$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '二维码';
}

// Path: dialogs.quickActions
class _Translations$dialogs$quickActions$zh_CN extends Translations$dialogs$quickActions$en {
  _Translations$dialogs$quickActions$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '快速操作';
  @override
  String get counter => '计数器';
  @override
  String get prefix => '前缀';
  @override
  String get padZero => '以零填充';
  @override
  String get sortBeforeCount => '事先以字母顺序排序';
  @override
  String get random => '随机';
}

// Path: dialogs.quickSaveNotice
class _Translations$dialogs$quickSaveNotice$zh_CN extends Translations$dialogs$quickSaveNotice$en {
  _Translations$dialogs$quickSaveNotice$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.general.quickSave;
  @override
  String get content => '自动接受所有文件传输请求。请注意，这会让此网络中的所有人都可以向你发送文件。';
}

// Path: dialogs.quickSaveFromFavoritesNotice
class _Translations$dialogs$quickSaveFromFavoritesNotice$zh_CN extends Translations$dialogs$quickSaveFromFavoritesNotice$en {
  _Translations$dialogs$quickSaveFromFavoritesNotice$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.general.quickSaveFromFavorites;
  @override
  List<String> get content => [
    '当前会自动接受收藏夹中设备的文件请求。',
  ];
}

// Path: dialogs.pin
class _Translations$dialogs$pin$zh_CN extends Translations$dialogs$pin$en {
  _Translations$dialogs$pin$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入 PIN';
}

// Path: dialogs.sendModeHelp
class _Translations$dialogs$sendModeHelp$zh_CN extends Translations$dialogs$sendModeHelp$en {
  _Translations$dialogs$sendModeHelp$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '发送模式';
  @override
  String get single => '发送文件给一个接收者。已选择的文件在发送后会取消选择。';
  @override
  String get multiple => '发送文件给多个接收者。已选择的文件在发送后不会取消选择。';
  @override
  String get link => '未安装 ${_root.appName} 的接收者可以在浏览器中打开链接以下载选中的文件。';
}

// Path: dialogs.zoom
class _Translations$dialogs$zoom$zh_CN extends Translations$dialogs$zoom$en {
  _Translations$dialogs$zoom$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => 'URL';
}

// Path: settingsTab.general.brightnessOptions
class _Translations$settingsTab$general$brightnessOptions$zh_CN extends Translations$settingsTab$general$brightnessOptions$en {
  _Translations$settingsTab$general$brightnessOptions$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get system => '跟随系统';
  @override
  String get dark => '深色';
  @override
  String get light => '浅色';
}

// Path: settingsTab.general.colorOptions
class _Translations$settingsTab$general$colorOptions$zh_CN extends Translations$settingsTab$general$colorOptions$en {
  _Translations$settingsTab$general$colorOptions$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get system => '跟随系统';
  @override
  String get oled => 'OLED';
  @override
  String get custom => '自定义';
}

// Path: settingsTab.general.languageOptions
class _Translations$settingsTab$general$languageOptions$zh_CN extends Translations$settingsTab$general$languageOptions$en {
  _Translations$settingsTab$general$languageOptions$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get system => '跟随系统';
}

// Path: settingsTab.network.networkOptions
class _Translations$settingsTab$network$networkOptions$zh_CN extends Translations$settingsTab$network$networkOptions$en {
  _Translations$settingsTab$network$networkOptions$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get all => '所有';
  @override
  String get filtered => '已过滤';
}

// Path: progressPage.total.title
class _Translations$progressPage$total$title$zh_CN extends Translations$progressPage$total$title$en {
  _Translations$progressPage$total$title$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String sending({required Object time}) => '总进度 (${time})';
  @override
  String get finishedError => '已完成，但发生错误';
  @override
  String get canceledSender => '发送者已取消';
  @override
  String get canceledReceiver => '接收者已取消';
}

// Path: whatsNewPage.changes.v1_18_0
class _Translations$whatsNewPage$changes$v1_18_0$zh_CN extends Translations$whatsNewPage$changes$v1_18_0$en with WhatsNewStrings {
  _Translations$whatsNewPage$changes$v1_18_0$zh_CN._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  List<String> get changes => [
    '加密不再减缓传输速度。如果您之前将其关闭，则现在已在此设备上重新启用。',
    '来自收藏夹的请求现在会被自动接受。这项功能是默认打开的，可以在设置中禁用。',
    '在Android上，当应用处于后台或屏幕关闭时，传输仍会继续。在iOS上，应用仍必须保持在前台。',
  ];
}
