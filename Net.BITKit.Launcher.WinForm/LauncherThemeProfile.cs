using System.Reflection;
using System.Windows.Media;

namespace Net.BITKit.Launcher.WinForm;

internal sealed record LauncherThemeProfile(
    bool IsTokyo,
    string BrandDialogTitle,
    string WindowTitleDefault,
    string HeaderSubtitle,
    string RailTopLabel,
    string ChannelLabel,
    string Phase1Label,
    string Phase2Label,
    string Phase3Label,
    string InstallEyebrow,
    string InstallTitleLine1,
    string InstallTitleLine2,
    string InstallDescription,
    string SyncEyebrow,
    string SyncTitleLine1,
    string SyncTitleLine2,
    string SyncDescription,
    string ReadyEyebrow,
    string ReadyTitleLine1,
    string ReadyTitleLine2,
    string ReadyDescription,
    string ReadyStatusText,
    string InstallButtonText,
    string InstallButtonCaption,
    string LaunchButtonText,
    string LaunchButtonCaption,
    string DefaultAnnouncementTitle,
    string DefaultAnnouncementContent,
    string DefaultPreviewInstallPath,
    string RootBackgroundHex,
    string HeaderBackgroundHex,
    string RailBackgroundHex,
    string FooterBackgroundHex,
    string PanelBackgroundHex,
    string PanelTopBorderHex,
    string AccentHex,
    string AccentHoverHex,
    string AccentTintHex,
    string PrimaryForegroundHex,
    string LineHex,
    string ScrimLeft0Hex,
    string ScrimLeft1Hex,
    string ScrimLeft2Hex,
    string ScrimLeft3Hex,
    string ScrimBottom0Hex,
    string ScrimBottom1Hex,
    string ScrimBottom2Hex)
{
    public static LauncherThemeProfile Load()
    {
        var values = Assembly.GetEntryAssembly()?
            .GetCustomAttributes<AssemblyMetadataAttribute>()
            .Where(a => a.Key.StartsWith("BITKit.", StringComparison.Ordinal))
            .ToDictionary(a => a.Key, a => a.Value ?? "", StringComparer.Ordinal)
            ?? new Dictionary<string, string>();

        values.TryGetValue("BITKit.Theme", out var theme);
        values.TryGetValue("BITKit.ProductId", out var productId);

        var isTokyo = string.Equals(theme, "tokyo", StringComparison.OrdinalIgnoreCase)
                      || (!string.IsNullOrWhiteSpace(productId)
                          && productId.Contains("tokyo", StringComparison.OrdinalIgnoreCase));

        return isTokyo ? CreateTokyo() : CreateDefault();
    }

    public static LauncherThemeProfile CreateTokyo() => new(
        IsTokyo: true,
        BrandDialogTitle: "Like Tokyo",
        WindowTitleDefault: "Like Tokyo 启动器",
        HeaderSubtitle: "TOKYO IMMERSIVE LANGUAGE LAUNCHER",
        RailTopLabel: "LIKEXUE / TOKYO",
        ChannelLabel: "TOKYO EXPRESS CHANNEL / CN-01",
        Phase1Label: "安装",
        Phase2Label: "更新",
        Phase3Label: "出发",
        InstallEyebrow: "WELCOME TO TOKYO",
        InstallTitleLine1: "开启你的",
        InstallTitleLine2: "东京之旅",
        InstallDescription: "下载并安装 Like Tokyo 完整客户端，自动建立高速增量更新索引。",
        SyncEyebrow: "SYNCING TOKYO WORLD",
        SyncTitleLine1: "正在准备",
        SyncTitleLine2: "最新旅程",
        SyncDescription: "所有资源在写入前均经过 SHA-256 完整性校验，确保顺畅启程。",
        ReadyEyebrow: "READY TO DEPART",
        ReadyTitleLine1: "东京已就绪",
        ReadyTitleLine2: "欢迎出发",
        ReadyDescription: "本地资源已同步至最新版本，点击下方按钮立刻进入东京。",
        ReadyStatusText: "准备就绪，可以出发",
        InstallButtonText: "开始安装",
        InstallButtonCaption: "INSTALL NOW",
        LaunchButtonText: "进入东京",
        LaunchButtonCaption: "START JOURNEY",
        DefaultAnnouncementTitle: "最新公告",
        DefaultAnnouncementContent: "启动器会自动将 Like Tokyo 保持在最新版本。",
        DefaultPreviewInstallPath: @"D:\Games\LikeTokyo",
        RootBackgroundHex: "#0A1424",
        HeaderBackgroundHex: "#CC0B1526",
        RailBackgroundHex: "#AD0B1526",
        FooterBackgroundHex: "#E80A1322",
        PanelBackgroundHex: "#DC0D182C",
        PanelTopBorderHex: "#CC38BDF8",
        AccentHex: "#38BDF8",
        AccentHoverHex: "#7DD3FC",
        AccentTintHex: "#2B38BDF8",
        PrimaryForegroundHex: "#061524",
        LineHex: "#5578A9D8",
        ScrimLeft0Hex: "#DC0A1426",
        ScrimLeft1Hex: "#A80C182D",
        ScrimLeft2Hex: "#440C182D",
        ScrimLeft3Hex: "#180C182D",
        ScrimBottom0Hex: "#CC091222",
        ScrimBottom1Hex: "#00091222",
        ScrimBottom2Hex: "#48091222");

    public static LauncherThemeProfile CreateDefault() => new(
        IsTokyo: false,
        BrandDialogTitle: "BITFALL",
        WindowTitleDefault: "BITFALL Launcher",
        HeaderSubtitle: "FIELD OPERATIONS LAUNCHER",
        RailTopLabel: "ATLAS / BITKIT",
        ChannelLabel: "SECURE DEPLOYMENT CHANNEL / CN-01",
        Phase1Label: "部署",
        Phase2Label: "同步",
        Phase3Label: "就绪",
        InstallEyebrow: "INITIAL DEPLOYMENT",
        InstallTitleLine1: "部署你的",
        InstallTitleLine2: "作战终端",
        InstallDescription: "安装完整游戏资源，并为后续增量更新建立本地校验索引。",
        SyncEyebrow: "RESOURCE SYNCHRONIZATION",
        SyncTitleLine1: "正在建立",
        SyncTitleLine2: "前线资源",
        SyncDescription: "所有文件在进入游戏目录前均经过完整性验证。",
        ReadyEyebrow: "OPERATION READY",
        ReadyTitleLine1: "区域已开放",
        ReadyTitleLine2: "等待进入",
        ReadyDescription: "本地资源完整，当前版本与远端部署清单一致。",
        ReadyStatusText: "全部系统就绪",
        InstallButtonText: "开始部署",
        InstallButtonCaption: "INSTALL GAME",
        LaunchButtonText: "开始行动",
        LaunchButtonCaption: "LAUNCH APPLICATION",
        DefaultAnnouncementTitle: "行动简报",
        DefaultAnnouncementContent: "启动器会保持应用为最新版本。",
        DefaultPreviewInstallPath: @"D:\Games\BITFALL",
        RootBackgroundHex: "#11140F",
        HeaderBackgroundHex: "#B5070907",
        RailBackgroundHex: "#94060806",
        FooterBackgroundHex: "#ED050705",
        PanelBackgroundHex: "#E10A0D0A",
        PanelTopBorderHex: "#AADED2AC",
        AccentHex: "#D2B160",
        AccentHoverHex: "#F2D481",
        AccentTintHex: "#22D2B160",
        PrimaryForegroundHex: "#11130E",
        LineHex: "#554F3D",
        ScrimLeft0Hex: "#FA050705",
        ScrimLeft1Hex: "#EA070907",
        ScrimLeft2Hex: "#78070806",
        ScrimLeft3Hex: "#43050605",
        ScrimBottom0Hex: "#D9050604",
        ScrimBottom1Hex: "#00050604",
        ScrimBottom2Hex: "#60050604");

    public static SolidColorBrush BrushFromHex(string hex) =>
        new((Color)ColorConverter.ConvertFromString(hex));
}
