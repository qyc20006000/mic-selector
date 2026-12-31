// 优先顺序和切换规则。
//
// 平时用列表里排在最前的已连接麦克风。用户手动选了别的（在本应用或系统设置里），
// 就一直用那个，直到它断开、接入了排名第一的麦克风，或用户调整了顺序。
import AppKit
import CoreAudio

struct Mic: Codable, Identifiable, Equatable {
    var uid: String
    var name: String
    var transport: UInt32
    var id: String { uid }

    var symbol: String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("iphone") { return "iphone" }
        if n.contains("webcam") || n.contains("camera") { return "web.camera" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "waveform"
        default: return "mic.fill"
        }
    }

    /// 菜单栏空间有限，去掉多余的词并截短。
    var shortName: String {
        let trimmed = name.replacingOccurrences(of: " Microphone", with: "")
        return trimmed.count > 16 ? trimmed.prefix(15) + "…" : trimmed
    }
}

final class MicModel: ObservableObject {
    @Published private(set) var mics: [Mic] = []          // 按优先级，含未连接的
    @Published private(set) var connected: Set<String> = []
    @Published private(set) var currentUID: String?
    @Published private(set) var manualUID: String?
    @Published var showName: Bool { didSet { defaults.set(showName, forKey: "showName") } }

    var current: Mic? { mics.first { $0.uid == currentUID } }
    var onUpdate: () -> Void = {}

    private let defaults = UserDefaults.standard
    private let graceSeconds = 10.0       // 新设备连上后这段时间内抢走默认输入，视为系统所为
    private var devices: [InputDevice] = []
    private var firstSeen: [String: Date] = [:]
    private var settledBest: String?      // 上次处理完时的状态
    private var settledConnected: Set<String> = []
    private var settledCurrent: String?
    private var pending: DispatchWorkItem?

    init() {
        defaults.register(defaults: ["showName": true])
        showName = defaults.bool(forKey: "showName")
        if let data = defaults.data(forKey: "mics"), let saved = try? JSONDecoder().decode([Mic].self, from: data) {
            mics = saved
        }
    }

    func start() {
        refresh(seenAt: .distantPast)
        useBest()
        Audio.onChange { [weak self] in
            guard let self else { return }
            refresh(seenAt: Date())
            scheduleSettle()
        }
    }

    // MARK: 用户操作

    func move(from source: IndexSet, to destination: Int) {
        mics.move(fromOffsets: source, toOffset: destination)
        save()
        useBest()
    }

    func move(_ mic: Mic, to index: Int) {
        guard let from = mics.firstIndex(of: mic), mics.indices.contains(index), from != index else { return }
        move(from: [from], to: index > from ? index + 1 : index)
    }

    func use(_ mic: Mic) {
        manualUID = mic.uid == best ? nil : mic.uid
        apply()
    }

    func useBest() {
        manualUID = nil
        apply()
    }

    func forget(_ mic: Mic) {
        guard !connected.contains(mic.uid) else { return }
        mics.removeAll { $0.uid == mic.uid }
        save()
    }

    // MARK: 切换规则

    private var best: String? { mics.first { connected.contains($0.uid) }?.uid }

    /// 插拔时会连续收到多个通知，等设备稳定后再处理一次。
    private func scheduleSettle() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settle() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func settle() {
        refresh(seenAt: Date())
        if let manual = manualUID, !connected.contains(manual) { manualUID = nil }

        if let best, best != settledBest, !settledConnected.contains(best) {
            useBest()                                   // 接入了更优先的麦克风
        } else if let current = currentUID, current != (manualUID ?? best) {
            let isNew = firstSeen[current].map { Date().timeIntervalSince($0) < graceSeconds } ?? false
            let previousGone = settledCurrent.map { !connected.contains($0) } ?? true
            if isNew || previousGone {
                apply()                                 // 是系统自动换的，换回来
            } else {
                manualUID = current == best ? nil : current   // 用户在系统设置里选的，尊重它
                remember()
            }
        } else {
            if manualUID == best { manualUID = nil }
            remember()
        }
        onUpdate()
    }

    private func apply() {
        let target = manualUID ?? best
        if let device = devices.first(where: { $0.uid == target }), device.uid != currentUID {
            let status = Audio.setDefaultInput(device.id)
            NSLog("MicBar: 切换到 \(device.name)，状态 \(status)")
        }
        refresh(seenAt: Date())
        remember()
    }

    private func remember() {
        settledBest = best
        settledConnected = connected
        settledCurrent = currentUID
    }

    // MARK: 设备列表

    private func refresh(seenAt time: Date) {
        devices = Audio.inputs()
        let uids = Set(devices.map(\.uid))
        firstSeen = firstSeen.filter { uids.contains($0.key) }
        for uid in uids where firstSeen[uid] == nil { firstSeen[uid] = time }

        let currentID = Audio.defaultInput()
        let current = devices.first { $0.id == currentID }?.uid
        merge(uids: uids, current: current)
        if connected != uids { connected = uids }
        if currentUID != current { currentUID = current }
        onUpdate()
    }

    private func merge(uids: Set<String>, current: String?) {
        var updated = mics
        var added: [Mic] = []
        for device in devices {
            let mic = Mic(uid: device.uid, name: device.name, transport: device.transport)
            if let i = updated.firstIndex(where: { $0.uid == device.uid }) {
                updated[i] = mic
            } else if let i = updated.firstIndex(where: { $0.name == device.name && !uids.contains($0.uid) }) {
                updated[i] = mic            // 同一设备换了接口，UID 变了，保留原来的排名
            } else {
                added.append(mic)
            }
        }
        if updated.isEmpty {
            // 首次运行：当前默认 > 蓝牙 > 内建 > USB > 其他 > 虚拟
            func rank(_ mic: Mic) -> Int {
                if mic.uid == current { return 0 }
                switch mic.transport {
                case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return 1
                case kAudioDeviceTransportTypeBuiltIn: return 2
                case kAudioDeviceTransportTypeUSB: return 3
                case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return 5
                default: return 4
                }
            }
            added = added.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        }
        updated += added                    // 新设备排最后，不会自己抢占
        if updated != mics {
            mics = updated
            save()
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(mics), forKey: "mics")
    }
}
