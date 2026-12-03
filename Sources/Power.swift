import AppKit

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
        let (ok, _) = try run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", enabled ? "1" : "0"])
        guard ok else { throw DeskError.message("更改合盖设置需要管理员授权。") }
    })

    private static func run(_ path: String, _ args: [String]) throws -> (Bool, String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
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

    func toggle() throws {
        let wasOn = try control.read()
        // The flag can be changed in Terminal or by another utility.
        if let original = prefs.object(forKey: rollbackKey) as? Bool, original == wasOn {
            prefs.removeObject(forKey: rollbackKey)
        }
        let oldBaseline = prefs.object(forKey: rollbackKey) as? Bool
        let baseline = oldBaseline ?? wasOn
        prefs.set(baseline, forKey: rollbackKey)
        do { try control.write(!wasOn) } catch {
            if oldBaseline == nil { prefs.removeObject(forKey: rollbackKey) }
            throw error
        }
        guard try control.read() == !wasOn else { throw DeskError.message("系统未确认合盖设置已更改。") }
        if !wasOn == baseline { prefs.removeObject(forKey: rollbackKey) }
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
