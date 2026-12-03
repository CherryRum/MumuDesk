import Carbon
import Foundation

struct Shortcut: Equatable {
    static let letters: [(String, Int)] = [
        ("A",0),("B",11),("C",8),("D",2),("E",14),("F",3),("G",5),("H",4),("I",34),
        ("J",38),("K",40),("L",37),("M",46),("N",45),("O",31),("P",35),("Q",12),
        ("R",15),("S",1),("T",17),("U",32),("V",9),("W",13),("X",7),("Y",16),("Z",6)
    ]
    static let standard = Shortcut(key: 9, modifiers: controlKey | optionKey)
    let key: Int
    let modifiers: Int
    var title: String {
        [(controlKey,"⌃"), (optionKey,"⌥"), (shiftKey,"⇧"), (cmdKey,"⌘")]
            .filter { modifiers & $0.0 != 0 }.map(\.1).joined()
            + (Self.letters.first { $0.1 == key }?.0 ?? "?")
    }
}

final class HotKey {
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var current: Shortcut?
    var action: () -> Void = {}

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard err == noErr, id.signature == 0x4D75446B else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().action()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func set(_ shortcut: Shortcut) throws {
        if current == shortcut { return }
        var newKey: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4D75446B, id: 1)
        let result = RegisterEventHotKey(UInt32(shortcut.key), UInt32(shortcut.modifiers), id,
                                         GetApplicationEventTarget(), 0, &newKey)
        guard handler != nil, result == noErr, let newKey else {
            throw DeskError.message("快捷键注册失败，可能已被占用。请在设置中换一组。")
        }
        if let registration { UnregisterEventHotKey(registration) }
        registration = newKey
        current = shortcut
    }

    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
