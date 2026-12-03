import AppKit

enum PowerAuthorizationError: LocalizedError {
    case required, cancelled

    var errorDescription: String? {
        switch self {
        case .required: return "当前账户缺少更改合盖休眠的权限。"
        case .cancelled: return "已取消授权。"
        }
    }
}

struct PowerControl {
    var read: () throws -> Bool
    var write: (Bool) throws -> Void

    static let system = PowerControl(read: {
        let (ok, output) = try run("/usr/bin/pmset", ["-g"])
        guard ok, let line = output.split(separator: "\n").first(where: {
            $0.split(whereSeparator: \.isWhitespace).first == "SleepDisabled"
        }), let value = line.split(whereSeparator: \.isWhitespace).last,
            value == "0" || value == "1" else {
            throw DeskError.message("系统未返回可用的休眠状态。")
        }
        return value == "1"
    }, write: { enabled in
        let (ok, diagnostic) = try run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", enabled ? "1" : "0"])
        if !ok {
            if diagnostic.hasPrefix("sudo:") || diagnostic.hasPrefix("Sorry, user ") {
                throw PowerAuthorizationError.required
            }
            throw DeskError.message("系统未能更改合盖休眠设置。")
        }
    })

    static func authorize() throws {
        guard let script = Bundle.main.url(forResource: "authorize-sleep", withExtension: "applescript") else {
            throw DeskError.message("应用缺少授权组件，请重新安装 MumuDesk。")
        }
        let (ok, output) = try run("/usr/bin/osascript", [script.path])
        switch (ok, output.trimmingCharacters(in: .whitespacesAndNewlines)) {
        case (true, "authorized"): return
        case (true, "cancelled"): throw PowerAuthorizationError.cancelled
        default: throw DeskError.message("系统未能完成授权。请使用本机管理员账户重试。")
        }
    }

    private static func run(_ path: String, _ args: [String]) throws -> (Bool, String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        if path == "/usr/bin/sudo" {
            var environment = ProcessInfo.processInfo.environment
            environment["LC_ALL"] = "C"
            task.environment = environment
            task.standardError = pipe
        } else {
            task.standardError = FileHandle.nullDevice
        }
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }
}

final class SleepSession {
    let control: PowerControl
    private let prefs: UserDefaults
    private let rollbackKey = "sleepStateBeforeChange"

    init(control: PowerControl = .system, prefs: UserDefaults = .standard) {
        self.control = control
        self.prefs = prefs
    }

    func toggle(authorize: (() throws -> Void)? = nil) throws {
        let wasOn = try control.read()
        // The flag can be changed in Terminal or by another utility.
        if let original = prefs.object(forKey: rollbackKey) as? Bool, original == wasOn {
            prefs.removeObject(forKey: rollbackKey)
        }
        do {
            try write(target: !wasOn, original: wasOn)
        } catch PowerAuthorizationError.required {
            guard let authorize else { throw PowerAuthorizationError.required }
            try authorize()
            // Another app may have fulfilled this request while the dialog was open.
            if try control.read() == wasOn { try write(target: !wasOn, original: wasOn) }
        }
    }

    private func write(target: Bool, original: Bool) throws {
        let oldBaseline = prefs.object(forKey: rollbackKey) as? Bool
        let baseline = oldBaseline ?? original
        prefs.set(baseline, forKey: rollbackKey)
        do { try control.write(target) } catch {
            if oldBaseline == nil { prefs.removeObject(forKey: rollbackKey) }
            throw error
        }
        guard try control.read() == target else { throw DeskError.message("系统未确认合盖设置已更改。") }
        if target == baseline { prefs.removeObject(forKey: rollbackKey) }
    }

    // Persist the original state so the next launch can also repair an interrupted session.
    func restore() throws {
        guard let original = prefs.object(forKey: rollbackKey) as? Bool else { return }
        if try control.read() != original {
            try control.write(original)
            guard try control.read() == original else { throw DeskError.message("系统未恢复原休眠状态。") }
        }
        prefs.removeObject(forKey: rollbackKey)
    }
}
