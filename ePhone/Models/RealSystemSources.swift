//
//  RealSystemSources.swift
//  ePhone
//
//  Where the real system of each brand lives, and what a phone virtual
//  machine can do with it. Links point at the page that publishes it.
//  Checked on 19 December 2026.
//

import Foundation

/// What a real system source provides.
enum RealSystemStatus: String {
    /// A PC installer for a Microsoft emulator. It is x86 and not a QEMU
    /// image.
    case pcInstaller
    /// Signed or built for one device model. It cannot start in a virtual
    /// machine.
    case deviceOnly
    /// A raw ARM64 system image that can be attached as the third disk of the
    /// LineageOS VM. Boot support depends on the image.
    case gsi
    /// A free QEMU image with a one-tap preset in the New ePhone chooser.
    case qemuPreset
    /// The source publishes no system image at all.
    case noImage
    /// A guide for running the system on a PC, not a ready preset.
    case pcGuide

    var label: String {
        switch self {
        case .pcInstaller: return "PC 安装器"
        case .deviceOnly: return "仅设备"
        case .gsi: return "GSI 镜像"
        case .qemuPreset: return "一键预设"
        case .noImage: return "无镜像"
        case .pcGuide: return "PC 指南"
        }
    }

    var colorHex: String {
        switch self {
        case .pcInstaller: return "00A4EF"
        case .deviceOnly: return "FFA53D"
        case .gsi: return "4C8DFF"
        case .qemuPreset: return "3DDC84"
        case .noImage: return "8A94A6"
        case .pcGuide: return "FFA53D"
        }
    }
}

/// One real system image and the page its owner publishes it on.
struct RealSystemSource: Identifiable {
    let id: String
    let brand: PhoneBrand
    /// Name of the system, for example "One UI".
    let system: String
    /// Name of the page, for example "SamMobile firmware archive".
    let sourceName: String
    let urlString: String
    let license: String
    let status: RealSystemStatus
    let detail: String

    var url: URL? {
        URL(string: urlString)
    }
}

/// Short honest summary for one brand.
struct RealSystemBrandNote: Identifiable {
    let brand: PhoneBrand
    let headline: String
    let note: String

    var id: String { brand.rawValue }
}

enum RealSystemsCatalog {
    /// Vendor GSI source pages opened by the buttons in the app.
    static let hyperOSGSIPage = "https://t.me/mysticgsi/3778"
    static let oneUIGSIPage = "https://sourceforge.net/projects/mystic-gsi-updates/files/OneUI/"
    static let hyperOSQEMUProof = "https://github.com/SamuraiArtem/android-lineage-emulator"
    static let hyperOSArchivePage = "https://archive.org/details/hyperos-unicorn-15-os-2.0.3.0.-vlecnxm-ab-20261113-beyond-gsi"
    static let oneUIArchivePage = "https://archive.org/details/oneui-b-6q-16-f-741-bxxu-2-cyd-7-ab-20250415-mystic-gsi"
    static let oxygenOSGSIPage = "https://sourceforge.net/projects/mystic-gsi-updates/files/Oxygen/"
    static let fireOSRepackPage = "https://github.com/worthdoingbadly/fireos-android-emulator-repack"
    static let ubuntuTouchImagePage = "https://github.com/ePhone-ios/ePhone/releases/tag/ubuntu-touch-x86"
    static let windowsPhoneGuide = "https://betawiki.net/wiki/Guide:Windows_10_build_15035_Installation_on_QEMU"
    static let windowsPhoneThread = "https://www.betaarchive.com/forum/viewtopic.php?t=40522"

    /// The brands this sheet covers, with the selected brand first.
    static func orderedBrands(selected: PhoneBrand) -> [PhoneBrand] {
        let covered: [PhoneBrand] = [.samsung, .xiaomi, .huawei, .amazon, .oneplus, .oppo, .tecno, .infinix, .palm, .alcatel, .blackberry, .linux, .windowsPhone]
        guard covered.contains(selected) else { return covered }
        return [selected] + covered.filter { $0 != selected }
    }

    static func notes(for brand: PhoneBrand) -> RealSystemBrandNote? {
        brandNotes.first { $0.brand == brand }
    }

    static func sources(for brand: PhoneBrand) -> [RealSystemSource] {
        sources.filter { $0.brand == brand }
    }

    static let brandNotes: [RealSystemBrandNote] = [
        RealSystemBrandNote(
            brand: .samsung,
            headline: "One UI 8有一个一键GSI预设.",
            note: "三星舰 One UI只用于银河手机。 三星卡片的一款预设下载免费的LineageOS 24 VM作为底盘和4.5GBOne UI 8 GSI(一个来自Galaxy Z Flip 6 F741B固件的非官方神秘GSI端口,来自社区 互联网档案馆),检查MD5并附加作为第三盘. 在 LineageOS 启动菜单中,将 SELinux 设置为 Permissive,并从/dev/block/vdc.ePhone 中选择 Boot GSI 不托管图像,也不授予许可证."
        ),
        RealSystemBrandNote(
            brand: .xiaomi,
            headline: "HyperOS作为一键GSI预设来到Redmi卡片.",
            note: "小米飞船HyperOS作为一个型号的快速启动包. Redmi卡片有一个一键 HyperOS预设:它下载免费的LineageOS 24 VM作为底盘,以及6.1GB原始的HyperOS 2 GSI(一个非官方的端口,来自一个社区 互联网档案馆的项目),检查副本并附加GSI作为第三盘. 在LineageOS的启动菜单中,将SELinux设置为Permissive,并从/dev/block/vdc.ePhone中选择Boot GSI不托管GSI,也不授予许可证."
        ),
        RealSystemBrandNote(
            brand: .huawei,
            headline: "OpenHarmony 7.0作为QEMU手机包在华为卡片上运行.",
            note: "OpenHarmony是HarmonyOS的自由基地. 华为卡片的预设是OpenHarmony 7.0 one-tapQEMU手机包:下载上游arm64存档,检查SHA-256并设置自己的内核,ramdisk和六盘. 其运行时有4个核心,1至4个GB的RAM. Real HarmonyOS是专有的,并且只使用设备."
        ),
        RealSystemBrandNote(
            brand: .amazon,
            headline: "亚马逊最新消息的火力OS 8 启动在火砖上.",
            note: "Amazon发布Fire OS作为Fire平板电脑的块更新文件. \"火砖\"预设下载了亚马逊自己的更新服务器(1.4GB)对\"火砖\"(Fire HD 10)(13th Gen)进行真实的OS 8.3.3.8更新,并检查其SHA-256. ePhone解开更新,从传输列表和Brotli系统数据中构建一个原始的系统镜像,并在ARM核心上用自己的内核和ramdisk和一个数据磁盘将Fire OS启动. GuestRAM滑轮覆盖512MB至4GB(2GB默认). 亚马逊条款适用."
        ),
        RealSystemBrandNote(
            brand: .oneplus,
            headline: "OxygenOS 16有一个一键GSI预设.",
            note: "OnePlus飞船OxygenOS只用于OnePlus手机. OnePlus卡片有一个预设:它将免费的LineageOS 24 VM(1.07GB)作为基盘下载,以及一个5.0GBOxygenOS 16 GSI(从OnePlus OP595DL1固件,从项目SourceForge文件夹下载一个非官方的神秘GSI端口),检查MD5,并将图像作为第三盘附加. 在 LineageOS 启动菜单中,将 SELinux 设定为 Permissive,并从/dev/block/vdc.ePhone 中选择 Boot GSI 不托管图像,也不授予许可证."
        ),
        RealSystemBrandNote(
            brand: .oppo,
            headline: "ColorOS有一个一键GSI预设.",
            note: "OPPO船 ColorOS只用于手机. OPPO卡片有一个预设:它将免费的LineageOS 24 VM(1.07GB)作为底盘下载,并装有4.5GBColorOS 16 GSI(从OPPO/OnePlusColorOS固件中一个非官方的神秘GSI端口,从项目SourceForge文件夹中构建OP64DDL1),检查MD5并附上图像作为第三盘. 在 LineageOS 启动菜单中,将 SELinux 设定为 Permissive,并从/dev/block/vdc.ePhone 中选择 Boot GSI 不托管图像,也不授予许可证."
        ),
        RealSystemBrandNote(
            brand: .tecno,
            headline: "HiOS有一个一键GSI预设.",
            note: "TECHNO舰只为它的手机而战. Tecno卡片有一个预设:它从SourceForge上的免费社区NOPSGSI项目下载免费LineageOS 24 VM(1.07GB)作为基盘,以及6.7GBHiOS 15 GSI用于TECHNO CM5(建造112074,2026年12月),检查MD5,并将图像作为第三磁盘附加. 在 LineageOS 启动菜单中,将 SELinux 设定为 Permissive,并从/dev/block/vdc.ePhone 中选择 Boot GSI 不托管图像,也不授予许可证."
        ),
        RealSystemBrandNote(
            brand: .infinix,
            headline: "XOS有一个单塔的GSI预设.",
            note: "Infinix飞船XOS只用于它的手机. Infinix卡片有一个预设:它从SourceForge上的自由社区NOPSGSI项目下载免费的LineageOS 24 VM(1.07GB)作为底盘和5.4GBXOS 14 GSI为Infinix X6882(建造260116V1721,2026年11月),检查MD5并附图作为第三盘. 在 LineageOS 启动菜单中,将 SELinux 设定为 Permissive,并从/dev/block/vdc.ePhone 中选择 Boot GSI 不托管图像,也不授予许可证."
        ),
        RealSystemBrandNote(
            brand: .palm,
            headline: "webOS继续作为LuneOS,在x86核心上.",
            note: "Palm WebOS作为LuneOS生活于webOS-ports社区. Palm卡片有一个预设:它从webOS-ports GitHub发行版下载了官方LuneOS x86-64模拟器包(2023年5月建成,一个548MBZIP配有一台1.6GBVMware VMDK磁盘),检查了SHA-256并解开磁盘. ePhone在x86核心上设置了PC机,SeaBIOS,一台IDE磁盘,USB输入和一台e1000网络卡,使用virtio-gpu显示,所以LuneOS使用自己的内核. 没有锁着 LuneOS是自由软件."
        ),
        RealSystemBrandNote(
            brand: .alcatel,
            headline: "阿尔卡特卡片上的Firefox OS 1.3启动.",
            note: "Firefox OS(Boot2Gecko)停用,但真正的构建幸存. Alcatel One Touch Fire卡片有一个预设:它从社区 互联网档案馆的存檔中下载了Alcatel One Touch Fire(hamachi, 2015 VenezuelaROM, 114MBtar.xz)真正的Firefox OS 1.3原厂固件,检查MD5并在firefoxos/.ePhone下拆卸固件,从boot.img取内核和Ramdisk,使用188MBsystem.img作为主磁盘,并添加一个数据磁盘. Firefox OS 启动在ARM核心上配有客机RAM滑翔机(512MB至4GB,2GB默认). Mozilla停止Firefox OS,供应商的固件条款适用."
        ),
        RealSystemBrandNote(
            brand: .blackberry,
            headline: "BlackBerry 10模拟器,从安装器中拆卸,用于x86核心.",
            note: "BlackBerry 10已停用,但BlackBerry自己的BlackBerry 10设备模拟器(BB10 10.3.1 build 2576, 2015)是公司发布的用于应用测试的真实OS图像. BlackBerry卡片有一个预设:从社区互联网存档副本下载1.1GB模拟器安装器,检查MD5,将模拟器ZIP从安装器中拉出,在黑莓/下解包VMware磁盘,并删除安装器和中间ZIP. 在卡片上导入的模拟器ZIP或.vmdk磁盘的设置方式相同. ePhone用PC机,SeaBIOS,一台IDE磁盘,USB输入和一台e1000网络卡(2个核心,1–2个GBRAM)在x86核心上设置. 稀疏的模拟器磁盘开始于约1.9GB,并可以像BlackBerry 10写的那样成长到它的8GB虚拟大小,因此保持它的空闲空间. 供应商的条件适用。"
        ),
        RealSystemBrandNote(
            brand: .linux,
            headline: "Ubuntu Touch x86-64QEMU影像,由ePhone主持,为x86核心设定.",
            note: "Linux卡片有一个预设: Ubuntu Touch by UBports 作为 x86-64QEMU图像. 1个点击下载了ePhone托管的UBports主线通用AMd64图像的压缩拷贝(1个.img.gz约1.19GB),检查了SHA-256,解包了5个GB磁盘,并用PC机,SeaBIOS,1个IDE磁盘,USB输入和1个e1000网络卡设置在x86核心上. Ubuntu Touch是免费软件,包括用于应用的OpenStore. ePhone主机为压缩副本,因为图像是自由软件. 也可以导入自己的ARM64 Linux磁盘:ePhone用捆绑的UEFI固件设置."
        ),
        RealSystemBrandNote(
            brand: .windowsPhone,
            headline: "Windows 10 Mobile 14393是x86,并有一个单塔预设.",
            note: "Windows Phone卡片为微软的Windows 10 Mobile 14393模拟磁盘预设了一键 x86. 它下载了一台2.2GB社区 互联网档案馆的存檔,存档日期SIP,检查其SHA-256,解包一台2.9GBVHD,并用q35,Core 2 Duo,2个核心和一个IDE磁盘将其启动放在x86核心上,到达Windows 10 Mobile Start屏幕. Windows 10 Mobile Building 14393是这个卡片上提供的x86手机模拟器图像. 一个32位的ARM构建15035 VHD只是PC配方:它需要Linaro 32位的ARMUEFI,一个ARM32 virtio-blk驱动器和一个TrustZone强制的QEMU构建. 卢米亚固件只是设备"
        )
    ]

    static let sources: [RealSystemSource] = [
        // MARK: Samsung
        RealSystemSource(
            id: "samsung-oneui-firmware",
            brand: .samsung,
            system: "One UI(银河固件)",
            sourceName: "SamMobile 固件存档",
            urlString: "https://www.sammobile.com/firmwares/archive/",
            license: "三星专有",
            status: .deviceOnly,
            detail: "真正的银河系统模型的签名固件:AP、BL、CP和CSC文件。 它需要手机的引擎和芯片 虚拟机器无法启动它。"
        ),
        RealSystemSource(
            id: "samsung-emulator-skin",
            brand: .samsung,
            system: "银河模拟器皮肤",
            sourceName: "三星开发者",
            urlString: "https://developer.samsung.com/galaxy-emulator-skin",
            license: "三星开发者术语",
            status: .noImage,
            detail: "三星发布Android Studio的帧和屏幕尺寸. 里面的系统是Google的,不是One UI. ePhone绘制自己的银河体."
        ),
        RealSystemSource(
            id: "samsung-oneui-gsi",
            brand: .samsung,
            system: "One UI GSI",
            sourceName: "神秘的GSI. 一个 UI 文件夹",
            urlString: oneUIGSIPage,
            license: "三星固件端口,无开放许可证",
            status: .gsi,
            detail: "从三星固件移植的ARM64系统镜像. 三星卡片有一个单塔One UI 8预设,将免费的LineageOS 24 VM下载作为底盘,并将One UI图像附加为第三盘. ePhone没有主机."
        ),

        // MARK: Xiaomi
        RealSystemSource(
            id: "xiaomi-hyperos-rom",
            brand: .xiaomi,
            system: "HyperOS 快速启动ROM",
            sourceName: "小米ROM下载",
            urlString: "https://c.mi.com/global/miuidownload/index",
            license: "小米专有",
            status: .deviceOnly,
            detail: "一个XPH0XZ到11个GB包件,用于一个小米型号. 里面装有手机的装货机 调制解调器和供应商文件 它不启动普通机器。"
        ),

        // MARK: Huawei
        RealSystemSource(
            id: "xiaomi-hyperos-gsi",
            brand: .xiaomi,
            system: "HyperOS 3 GSI 软件",
            sourceName: "神秘的GSI.",
            urlString: hyperOSGSIPage,
            license: "小米固件端口,没有开放许可证",
            status: .gsi,
            detail: "用于LineageOS VM的ARM64系统镜像. SamuraiArtem项目显示在QEMU推出HyperOS 3 GSI. Redmi牌还有一键HyperOS预设,使用不同的拷贝(HyperOS 2.0.3.0,来自互联网档案馆). 您仍然可以自己保存此图像并从/dev/block/vdc.中选择添加系统镜像( GSI) 和 Boot GSI 该图像是一个没有开放许可证的专有端口;ePhone不提供托管."
        ),
        RealSystemSource(
            id: "xiaomi-hyperos-archive-gsi",
            brand: .xiaomi,
            system: "HyperOS 2 GSI (一键预设)",
            sourceName: "互联网档案馆",
            urlString: hyperOSArchivePage,
            license: "小米固件端口,没有开放许可证",
            status: .gsi,
            detail: "HyperOS 2.0.3.0(Android 15,ARM64)从小米 12S Ultra 固件端口由超格西端端口. Redmi / HyperOS 2 GSI预设了这个原始的6.1GB图像和免费的LineageOS 24 VM作为底盘,检查归档的MD5并附加GSI作为第三盘. ePhone链接到项目而不提供托管."
        ),
        RealSystemSource(
            id: "xiaomi-hyperos-qemu-recipe",
            brand: .xiaomi,
            system: "QEMU中的超OS 3 GSI",
            sourceName: "SamuraiArtem/android-lineage-emulator",
            urlString: hyperOSQEMUProof,
            license: "第三方项目(LineageOS工具、GPL)",
            status: .gsi,
            detail: "QEMUVM配方和启动证据,用于LineageOS VM上的HyperOS 3 GSI,最近一次更新是2026年3月. 与上面的神秘GSI一起使用. 食谱为PCQEMU;ePhone在其第三Virtio磁盘上附加了相同的GSI."
        ),

        RealSystemSource(
            id: "huawei-openharmony-qemu",
            brand: .huawei,
            system: "OpenHarmony 7.0 (arm64).",
            sourceName: "harmony-contrib/ohos-qemu",
            urlString: "https://github.com/harmony-contrib/ohos-qemu/releases",
            license: "· OpenHarmony 7.0",
            status: .qemuPreset,
            detail: "OpenHarmony 7.0 arm64手机包,1.06GB,来自和谐相间/ohos-qemu.Tap Huawei,然后在其设置屏幕上点击下载OpenHarmony 7.0. ePhone验证SHA-256,解包tar.gz,并使用上游内核,ramdisk,六盘和命令行. ePhone使用最多4个核心,从未超过iPhone拥有,并设置RAM从1到4GB."
        ),
        RealSystemSource(
            id: "huawei-harmonyos",
            brand: .huawei,
            system: "和谐号/EMUI",
            sourceName: "华为西套房",
            urlString: "https://consumer.huawei.com/en/support/hisuite/",
            license: "华为专有公司",
            status: .deviceOnly,
            detail: "华为通过HiSuite和在线设备更新器更新真实手机. 它不发布系统镜像,也不发布另一个应用程序可以使用的模拟图像."
        ),

        // MARK: Amazon
        RealSystemSource(
            id: "amazon-fireos-update",
            brand: .amazon,
            system: "Fire OS 8.3.3.8 更新(一键预设)",
            sourceName: "亚马逊 火平板软件更新(Fire HD 10,13th Gen)",
            urlString: "https://fireos-tablet-src.s3.us-west-2.amazonaws.com/4amHNOvwW4KDYd5xDz75MnJ9nn/update-Fire_HD10_13th_Gen-RS8338_user_3339_0030132734852.bin",
            license: "亚马逊专有",
            status: .qemuPreset,
            detail: "真实的Fire OS 8.3.3.8 Block更新火HD 10(13th Gen),1.4GB来自亚马逊自己的更新服务器(SHA-256 4de7898ce718a11e924f33eb9ba504e59c26d79d86515c45d3ac45c44e79e0e). Fire卡片预设检查SHA-256,将boot.img,system.transform.list和system.new.dat.br 置于fireos/下,从传输列表和Brotli系统数据中构建一个原始的system.img,并将FireOS与它的内核,ramdisk和一个数据磁盘放在ARM核心上. 客机RAM滑轮覆盖512MB至4GB(2GB默认). 亚马逊条款适用;ePhone不托管文件."
        ),
        RealSystemSource(
            id: "amazon-fireos-repack",
            brand: .amazon,
            system: "Fire OS 重新包装项目",
            sourceName: "worthdoingbadly/fireos-android-emulator-repack",
            urlString: fireOSRepackPage,
            license: "亚马逊专有 ^ 社区脚本",
            status: .pcGuide,
            detail: "一个2024社区项目,其脚本重新包装了Fire HD 10(13th gen,Fire OS 8,Android 11,arm64)工厂更新的Android模拟器. 没有发布预建图像。 ePhone在火砖本身上解开更新并构建系统镜像,因此不需要PC重新包装."
        ),
        RealSystemSource(
            id: "oneplus-oxygenos-gsi",
            brand: .oneplus,
            system: "OxygenOS 16 GSI (一键预设)",
            sourceName: "神秘的GSI. 氧气文件夹",
            urlString: oxygenOSGSIPage,
            license: "OnePlus 固件端口, 无开放许可证",
            status: .gsi,
            detail: "OxygenOS 16(Android 16,ARM64)从OnePlus OP595DL1固件端口,由Mystic GSI提供. OnePlus / OxygenOS 16 GSI预设了免费的LineageOS 24 VM作为底盘和这个5.0GBZIP(内部一个9.5GBsystem.img),检查其MD5并附加作为第三盘. ePhone链接到它而不提供托管."
        ),
        RealSystemSource(
            id: "samsung-oneui-archive-gsi",
            brand: .samsung,
            system: "One UI 8 GSI(一键预设)",
            sourceName: "互联网档案馆 MysticGSI ZIP",
            urlString: oneUIArchivePage,
            license: "三星固件端口,无开放许可证",
            status: .gsi,
            detail: "1 UI 8(Android 16,ARM64)从三星Galaxy Z Flip 6(F741B)固件端口,由Mystic GSI提供. 预设下载一个社区 互联网档案馆的存檔,存档日期MysticGSI ZIP(4.5GB,MD5检查). Samsung / One UI 8 GSI预设下载免费的LineageOS 24 VM作为底盘,并附此图像作为第三盘. ePhone 不托管文件。"
        ),
        RealSystemSource(
            id: "linux-ubuntutouch-pinephone",
            brand: .linux,
            system: "Ubuntu 触摸(一次点击 x86-64 预设)",
            sourceName: "UBports 主线通用 amd64 图像(由 ePhone 主持)",
            urlString: ubuntuTouchImagePage,
            license: "免费软件( UBports, Ubuntu Touch)",
            status: .qemuPreset,
            detail: "Ubuntu Touch(UBports)主线通用AMd64映像,一个5GB的原始PC磁盘,带有自己的内核,initrd,rootloader和root文件系统. ePhone主机是一个压缩的.img.gz副本,因为Ubuntu Touch是自由软件. Linux卡片唯一的预设检查SHA-256,流出磁盘并用PC机,SeaBIOS,一台IDE磁盘,USB输入和一台e1000网络卡设置在x86核心上. Ubuntu Touch包括用于应用的OpenStore."
        ),

        // MARK: Windows Phone
        RealSystemSource(
            id: "windowsphone-81-emulator",
            brand: .windowsPhone,
            system: "Windows 手机8.1模拟器",
            sourceName: "微软下载中心",
            urlString: "https://download.microsoft.com/download/b/b/5/bb55e3e7-6f82-400a-969f-9b5bb116ef3b/MobileTools_EmulatorWP81.exe",
            license: "Microsoft SDK 许可证",
            status: .pcInstaller,
            detail: "开发者真实的Windows Phone 8.1图像. 它的x86带有一个遗留的BIOS和一个IDE磁盘,微软将其装在一个安装器内. Windows Phone卡片的单塔预设使用Windows 10 Mobile 14393代替. ePhone主机没有微软文件."
        ),
        RealSystemSource(
            id: "windowsphone-10-mobile-emulator",
            brand: .windowsPhone,
            system: "Windows 10 移动模拟器安装器",
            sourceName: "Microsoft Windows SDK 存档",
            urlString: "https://download.microsoft.com/download/E/3/4/E347E8C5-BD79-49AF-941C-D08893A45268/emulator/EmulatorSetup.exe",
            license: "Microsoft SDK 许可证",
            status: .pcInstaller,
            detail: "微软的Windows 10移动模拟器设置,构建14393. 它是x86,有一个BIOS和一个IDE磁盘. 在个人电脑上它需要Windows Hyper-V或VirtualBox. ePhone不使用此安装器:其x86预设下载社区 互联网档案馆 14393磁盘."
        ),
        RealSystemSource(
            id: "windowsphone-10-14393-archive",
            brand: .windowsPhone,
            system: "Windows 10 Mobile 14393(x86模拟磁盘)",
            sourceName: "互联网档案馆的社区 ZIP",
            urlString: "https://archive.org/details/Windows10MobileBuild14393",
            license: "Microsoft SDK 许可证( 社区上传; ePhone 不提供托管)",
            status: .qemuPreset,
            detail: "一个社区 互联网档案馆, 互联网档案馆, A Community Internet Archive ZIP (2.2GB), 配有一台2.9GBVHD,用于Windows 10 Mobile 14393模拟器. Tap Windows Phone,然后在它的设置屏幕上Tap Download Windows 10 Mobile. ePhone验证SHA-256,解开ZIP,并将x86核心上的VHD启动用q35,Core 2 Duo,2个核心,1536MBRAM和一个IDE磁盘,到达Windows 10 Mobile Start屏幕. 这是一份外部副本,不是微软的服务器. 微软的许可申请."
        ),
        RealSystemSource(
            id: "windowsphone-10-arm32-guide",
            brand: .windowsPhone,
            system: "Windows 10 ARM32 在QEMU上建造了 15035",
            sourceName: "BetaWiki 安装指南",
            urlString: windowsPhoneGuide,
            license: "微软专有性( Bring your VHD) \ 指导 CC BY- SA",
            status: .pcGuide,
            detail: "PCQEMU配方,用于特许构建15035 VHD. 它需要一个准备好的VHD,Linaro 32位的ARMUEFI15.10/15.12,一个ARM32 virtio-blk(紫色)驱动器和一个信托Zone强制的QEMU构建. Windows Phone卡片只有x86预设;由于股票ePhone核心没有为TrustZone补丁,所以应用程序中不提供32位的ARM VHD. ePhone 主机没有 Windows 文件。"
        ),
        RealSystemSource(
            id: "windowsphone-10-arm32-thread",
            brand: .windowsPhone,
            system: "Windows 10 ARM32 构建 15035 (BetaArchive)",
            sourceName: "BetaArchive 安装线程",
            urlString: windowsPhoneThread,
            license: "微软专有( 将您的 VHD 配置)",
            status: .pcGuide,
            detail: "长跑社区线与原QEMU/ARM32台阶及驱动笔记共建15035. 这是手动的PC配方,不是一键图像. 使用您被许可运行的 VHD。"
        )        ,
        RealSystemSource(
            id: "oppo-coloros-gsi", brand: .oppo, system: "ColorOS 16",
            sourceName: "SourceForge 上的神秘GSI文件夹",
            urlString: "https://sourceforge.net/projects/mystic-gsi-updates/files/ColorOS/",
            license: "专有端口( 无开放许可证; ePhone 不提供托管)",
            status: .qemuPreset,
            detail: "由Mystic GSI(OP64DDL1,2026年3月,4.5GBZIP,MD5 4b77c93824bc1200d3ad1c11d60522d6)编写的GSI端口. OPPO的卡片预设下载时,以免费的LineageOS 24 VM作为底盘,并附加为第三盘."
        ),
        RealSystemSource(
            id: "tecno-hios-gsi", brand: .tecno, system: "HiOS 15",
            sourceName: "SourceForge 上的 NOPSGSI 文件夹",
            urlString: "https://sourceforge.net/projects/nopsgsi/files/",
            license: "专有端口( 无开放许可证; ePhone 不提供托管)",
            status: .qemuPreset,
            detail: "非官方HiOS 15 GSI端口用于TECHNO CM5(建设112074,2026年12月,6.7GBZIP,MD5 d8b98590b9da7bfb3fa34acd9e1c6995) 来自自由社区NOPSGSI项目. Tecno卡片预设下载时以免费的LineageOS 24 VM作为底片."
        ),
        RealSystemSource(
            id: "infinix-xos-gsi", brand: .infinix, system: "XOS 14",
            sourceName: "SourceForge 上的 NOPSGSI 文件夹",
            urlString: "https://sourceforge.net/projects/nopsgsi/files/",
            license: "专有端口( 无开放许可证; ePhone 不提供托管)",
            status: .qemuPreset,
            detail: "用于Infinix X6882的非官方XOS 14 GSI端口(建设260116V1721,2026年11月,5.4GBZIP,MD5 5e24511501fb0d3b7128f8b13b12bc797) 来自自由社区NOPSGSI项目. Infinix卡片预设下载时以免费的LineageOS 24 VM作为底片."
        ),
        RealSystemSource(
            id: "palm-luneos", brand: .palm, system: "webOS（LuneOS）",
            sourceName: "WebOS-ports LuneOS 测试发布",
            urlString: "https://github.com/webOS-ports/luneos-testing/releases",
            license: "免费软件(LuneOS/webOS-ports)",
            status: .qemuPreset,
            detail: "LuneOS x86-64模拟器包(2023年5月,548MBZIP,SHA-256 52979f54bd39be00ffd 359088370d64ab837220ec41a6d23cdac7e9a41809a6),带有一台GBVMware VMDK磁盘. 棕榈砖预设检查SHA-256,解开磁盘,将其设置为x86核心上的IDE磁盘,并带有virtio-gpu显示器. 自由软件."
        ),
        RealSystemSource(
            id: "alcatel-firefoxos", brand: .alcatel, system: "Firefox 操作系统",
            sourceName: "Alcatel One Touch Fire 原厂固件(互联网档案馆)",
            urlString: "https://archive.org/details/images-hamachi-1.3.0.0-venezuela",
            license: "专有固件( 社区上传; ePhone 不提供托管)",
            status: .qemuPreset,
            detail: "Real Firefox OS 1.3 阿尔卡特一触火(hamachi)的原厂固件,114MBtar.xz,MD5 c53131c02c7 b02911ccb58a294e4c744. Alcatel卡片预设检查MD5,在firefoxos/下拆卸固件,从boot.img中取出内核和ramdisk,使用188MBsystem.img作为主磁盘,并添加一个数据磁盘. Firefox OS 启动在ARM核心上配有GuestRAM滑轮(512MB至4GB,2GB默认)."
        ),
        RealSystemSource(
            id: "blackberry-10-simulator", brand: .blackberry, system: "黑莓10号",
            sourceName: "BlackBerry 10 设备模拟器( 互联网存档)",
            urlString: "https://archive.org/details/blackberry10-device-simulator",
            license: "专有( BlackBerry; 社区上传; ePhone 不提供托管)",
            status: .qemuPreset,
            detail: "BlackBerry 10 设备模拟器用于 Linux, BB10 10.3.1 构建 2576 (2015), 1.1GB, MD5 656be03a81498b498aeb759cc95e05d6. 黑莓卡片预设检查MD5,将模拟器ZIP从安装器中拉出,在黑莓/下拆卸VMware磁盘,并删除安装器和中间ZIP. ePhone用PC机,SeaBIOS,一台IDE磁盘,USB输入和一台e1000网络卡(2个核心,1–2个GBRAM)在x86核心上设置. 稀疏的磁盘开始于约1.9GB,并可以发展到其8GB虚拟尺寸. 供应商的条件适用。"
        )
    ]
}
