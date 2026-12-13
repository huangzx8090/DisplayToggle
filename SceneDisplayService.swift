import ColorSync
import CoreGraphics
import Darwin
import Foundation

struct SceneDisplay {
    let id: CGDirectDisplayID
    let uuid: UUID
    let name: String
    let isBuiltin: Bool

    var device: SceneDevice {
        let hardware = isBuiltin ? nil : SceneHardware(vendor: CGDisplayVendorNumber(id),
            model: CGDisplayModelNumber(id), serial: CGDisplaySerialNumber(id))
        return SceneDevice(id: uuid, name: name, hardware: hardware)
    }

    var isAvailable: Bool {
        guard CGDisplayIsOnline(id) != 0, CGDisplayIsActive(id) != 0,
              CGDisplayIsAsleep(id) == 0, CGDisplayIsInMirrorSet(id) == 0,
              (CGDisplayIsBuiltin(id) != 0) == isBuiltin, DisplayInfo.uuid(id) == uuid else { return false }
        if isBuiltin { return Lid.state != .closed }
        return DisplayService.externalExclusionReason(id) == nil &&
            (DisplayInfo.properties(id)?["kCGDisplayIsVirtualDevice"] as? NSNumber)?.boolValue != true
    }
}

enum SceneBrightnessResult {
    case complete(String?)
    case preview(URL, DDCTransaction)
}

enum SceneDisplayService {
    static func displays(names: [CGDirectDisplayID: String] = [:]) -> [UUID: SceneDisplay] {
        let available = DisplayService.activeDisplays().compactMap { id -> SceneDisplay? in
            guard let uuid = DisplayInfo.uuid(id) else { return nil }
            let builtin = CGDisplayIsBuiltin(id) != 0
            let display = SceneDisplay(id: id, uuid: uuid,
                                       name: names[id] ?? (builtin ? "MacBook 内屏" : "外接显示器"),
                                       isBuiltin: builtin)
            return display.isAvailable ? display : nil
        }
        return Dictionary(grouping: available, by: \.uuid).compactMapValues {
            // 无法唯一识别时跳过设备，避免给另一块同款屏幕写入配置。
            $0.count == 1 ? $0.first : nil
        }
    }

    static func readSettings(names: [CGDirectDisplayID: String]) -> [SceneDisplaySettings] {
        let displays = displays(names: names).values.sorted {
            if $0.isBuiltin != $1.isBuiltin { return $0.isBuiltin }
            return $0.id < $1.id
        }
        let installed = displays.contains { !$0.isBuiltin } ? SceneColorService.installedProfiles() : []
        return displays.compactMap { display in
            let value = display.isBuiltin
                ? BuiltinSceneBrightness.read(display).map { Double($0) * 100 }
                : DDCService.readOne(HiDPIDisplay(display.id), feature: .brightness)?.percent
            let profile = SceneColorService.currentProfile(for: display)
            guard display.isAvailable else { return nil }
            var profiles: [SceneColorProfile] = []
            if let profile {
                profiles = [.factory] + installed
                if !profiles.contains(profile) { profiles.insert(profile, at: 1) }
            }
            return SceneDisplaySettings(id: display.uuid, name: display.name, isBuiltin: display.isBuiltin,
                                        brightness: value.map { Int($0.rounded()) }, profile: profile, profiles: profiles, hardware: display.device.hardware)
        }
    }

    static func setBrightness(_ brightness: Int, on display: SceneDisplay) -> SceneBrightnessResult {
        guard SceneDisplayTarget.brightnessRange.contains(brightness), display.isAvailable else {
            return .complete("显示器不可用或亮度超出范围")
        }
        if display.isBuiltin { return .complete(BuiltinSceneBrightness.set(brightness, on: display)) }

        let external = HiDPIDisplay(display.id)
        guard external.uuid == display.uuid else { return .complete("显示器已更换") }
        if HiDPIService.hasSafeBackup(excluding: external) {
            if let current = DDCService.readOne(external, feature: .brightness),
               matches(brightness, reading: current) { return .complete(nil) }
            guard display.isAvailable else { return .complete("显示器已不可用") }
            switch DDCService.set(external, feature: .brightness, percent: Double(brightness)) {
            case .success(let actual):
                return .complete(matches(brightness, reading: actual) ? nil : "显示器未回报设定的亮度")
            case .failure(let error):
                return .complete(error.message)
            }
        }

        switch DDCPreview.begin(display: external, feature: .brightness, percent: Double(brightness)) {
        case .unchanged:
            return .complete(nil)
        case .preview(let url, let transaction, let actual):
            if matches(brightness, reading: actual) { return .preview(url, transaction) }
            let error = DDCPreview.restoreNow(url, transaction: transaction)
            return .complete(error.map { "显示器未回报设定的亮度，还原：\($0)" } ?? "显示器未接受设定值，已还原")
        case .failure(let message):
            return .complete(message)
        }
    }

    private static func matches(_ brightness: Int, reading: DDCReading) -> Bool {
        reading.maximum > 0 && reading.current == UInt16((Double(brightness) * Double(reading.maximum) / 100).rounded())
    }
}

private enum BuiltinSceneBrightness {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getBrightness = framework.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: GetBrightness.self) }
    private static let setBrightness = framework.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: SetBrightness.self) }

    static func read(_ display: SceneDisplay) -> Float? {
        guard display.isBuiltin, display.isAvailable, let getBrightness, setBrightness != nil else { return nil }
        var value: Float = -1
        guard getBrightness(display.id, &value) == 0, (0...1).contains(value) else { return nil }
        return value
    }

    static func set(_ brightness: Int, on display: SceneDisplay) -> String? {
        guard let previous = read(display), let setBrightness else { return "内屏硬件亮度不可调" }
        let target = Float(brightness) / 100
        if abs(previous - target) <= 0.005 { return nil }
        guard display.isAvailable, setBrightness(display.id, target) == 0 else { return "未能设置内屏硬件亮度" }
        if let actual = read(display), abs(actual - target) <= 0.015 { return nil }
        if display.isAvailable { _ = setBrightness(display.id, previous) }
        return "未能确认内屏亮度，已尝试还原"
    }
}

enum SceneColorService {
    private struct Assignment {
        let profileID: AnyHashable
        let factory: URL
        let custom: URL?
        let actual: ColorSyncProfile
    }

    private final class Catalog {
        var names: [URL: String] = [:]
    }

    static func installedProfiles() -> [SceneColorProfile] {
        let catalog = Catalog()
        ColorSyncIterateInstalledProfiles({ info, context in
            guard let info, let context, let values = info as? [String: Any],
                  values[SceneColorService.key(kColorSyncProfileClass)] as? String == SceneColorService.key(kColorSyncSigDisplayClass),
                  values[SceneColorService.key(kColorSyncProfileColorSpace)] as? String == SceneColorService.key(kColorSyncSigRgbData),
                  let url = values[SceneColorService.key(kColorSyncProfileURL)] as? URL, url.isFileURL,
                  !url.pathComponents.contains("Displays") else { return true }
            let name = values[SceneColorService.key(kColorSyncProfileDescription)] as? String ??
                url.deletingPathExtension().lastPathComponent
            Unmanaged<SceneColorService.Catalog>.fromOpaque(context)
                .takeUnretainedValue().names[url.standardizedFileURL] = name
            return true
        }, nil, Unmanaged.passUnretained(catalog).toOpaque(), nil)
        return catalog.names.sorted { lhs, rhs in
            let order = lhs.value.localizedStandardCompare(rhs.value)
            return order == .orderedSame ? lhs.key.path < rhs.key.path : order == .orderedAscending
        }.map { .installed(name: $0.value, url: $0.key) }
    }

    static func currentProfile(for display: SceneDisplay) -> SceneColorProfile? {
        guard let state = assignment(for: display) else { return nil }
        guard let url = state.custom, url != state.factory else { return .factory }
        let name = ColorSyncProfileCopyDescriptionString(state.actual)?.takeRetainedValue() as String?
        return .installed(name: name ?? url.deletingPathExtension().lastPathComponent, url: url)
    }

    static func set(_ choice: SceneColorProfile, on display: SceneDisplay) -> String? {
        guard let original = assignment(for: display) else { return "当前显示器不支持切换 ICC 描述文件" }
        let target: URL?
        switch choice {
        case .factory: target = nil
        case .installed(_, let url): target = url.standardizedFileURL
        }
        guard let profile = rgbDisplayProfile(at: target ?? original.factory) else {
            return "描述文件已移除或不是可用的 RGB 显示描述文件"
        }
        if target == original.custom { return nil }
        guard write(target, profileID: original.profileID, to: display) else { return "macOS 未接受描述文件" }
        let expected = fingerprint(profile)
        for attempt in 0..<5 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.1) }
            guard display.isAvailable else { return "显示器已不可用，无法确认色彩设置" }
            if let actual = ColorSyncProfileCreateWithDisplayID(display.id)?.takeRetainedValue(),
               fingerprint(actual) == expected { return nil }
        }
        let restored = write(original.custom, profileID: original.profileID, to: display)
        return restored ? "未能确认色彩设置，已请求还原" : "未能确认或还原色彩设置"
    }

    private static func assignment(for display: SceneDisplay) -> Assignment? {
        // 内屏的参考模式由系统管理；这里只切换可校验当前 ICC 分配的外屏。
        guard !display.isBuiltin, display.isAvailable,
              let uuid = CFUUIDCreateFromString(nil, display.uuid.uuidString as CFString),
              let info = ColorSyncDeviceCopyDeviceInfo(kColorSyncDisplayDeviceClass?.takeUnretainedValue(), uuid)?
                  .takeRetainedValue() as? [String: Any],
              let factory = info[key(kColorSyncFactoryProfiles)] as? [AnyHashable: Any],
              let id = factory[key(kColorSyncDeviceDefaultProfileID)] as? AnyHashable ?? onlyProfileID(in: factory),
              let factoryInfo = factory[id] as? [String: Any],
              let factoryURL = factoryInfo[key(kColorSyncDeviceProfileURL)] as? URL else { return nil }
        let custom = (info[key(kColorSyncCustomProfiles)] as? [AnyHashable: Any])?[id] as? URL
        guard let current = rgbDisplayProfile(at: custom ?? factoryURL),
              let effective = ColorSyncProfileCreateWithDisplayID(display.id)?.takeRetainedValue(),
              fingerprint(current) == fingerprint(effective) else { return nil }
        return Assignment(profileID: id, factory: factoryURL.standardizedFileURL,
                          custom: custom?.standardizedFileURL, actual: effective)
    }

    private static func onlyProfileID(in factory: [AnyHashable: Any]) -> AnyHashable? {
        let ids = factory.keys.filter { factory[$0] is [String: Any] }
        return ids.count == 1 ? ids.first : nil
    }

    private static func write(_ url: URL?, profileID: AnyHashable, to display: SceneDisplay) -> Bool {
        guard display.isAvailable,
              let uuid = CFUUIDCreateFromString(nil, display.uuid.uuidString as CFString) else { return false }
        let value = url.map { $0 as CFURL as Any } ?? NSNull()
        let assignment = [profileID: value]
        return ColorSyncDeviceSetCustomProfiles(kColorSyncDisplayDeviceClass?.takeUnretainedValue(),
                                               uuid, assignment as CFDictionary)
    }

    private static func rgbDisplayProfile(at url: URL) -> ColorSyncProfile? {
        guard url.isFileURL, let profile = ColorSyncProfileCreateWithURL(url as CFURL, nil)?.takeRetainedValue(),
              let header = ColorSyncProfileCopyHeader(profile)?.takeRetainedValue() as Data?,
              header.count >= 20 else { return nil }
        // ColorSync 返回本机字节序的 ICC 头，两个 UInt32 分别是 mntr 和 RGB 空格。
        let isRGBDisplay = header.withUnsafeBytes { bytes in
            bytes.loadUnaligned(fromByteOffset: 12, as: UInt32.self) == 0x6D6E7472 &&
                bytes.loadUnaligned(fromByteOffset: 16, as: UInt32.self) == 0x52474220
        }
        return isRGBDisplay ? profile : nil
    }

    private static func fingerprint(_ profile: ColorSyncProfile) -> Data {
        withUnsafeBytes(of: ColorSyncProfileGetMD5(profile)) { Data($0) }
    }

    private static func key(_ raw: Unmanaged<CFString>?) -> String {
        raw?.takeUnretainedValue() as String? ?? ""
    }
}
