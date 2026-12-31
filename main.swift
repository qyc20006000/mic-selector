import AppKit
import Combine
import ServiceManagement
import SwiftUI

struct MicRow: View {
    let mic: Mic
    let rank: Int
    @ObservedObject var model: MicModel

    var body: some View {
        let isCurrent = mic.uid == model.currentUID
        let isConnected = model.connected.contains(mic.uid)
        HStack(spacing: 8) {
            Text("\(rank)").font(.caption).monospacedDigit().foregroundColor(.secondary).frame(width: 16)
            Image(systemName: mic.symbol).frame(width: 20)
                .foregroundColor(isCurrent ? .accentColor : .primary)
            Text(mic.name).lineLimit(1).truncationMode(.middle)
                .fontWeight(isCurrent ? .semibold : .regular)
            Spacer(minLength: 8)
            if isCurrent {
                Label("使用中", systemImage: "checkmark").font(.caption).foregroundColor(.accentColor)
            } else if isConnected {
                Button("使用") { model.use(mic) }.controlSize(.small)
                    .accessibilityLabel("使用 \(mic.name)")
            } else {
                Text("未连接").font(.caption).foregroundColor(.secondary)
            }
        }
        .opacity(isConnected ? 1 : 0.5)
        .frame(height: 24)
        .contentShape(Rectangle())
        .contextMenu {
            Button("移到最前") { model.move(mic, to: 0) }.disabled(rank == 1)
            Button("上移") { model.move(mic, to: rank - 2) }.disabled(rank == 1)
            Button("下移") { model.move(mic, to: rank) }.disabled(rank == model.mics.count)
            if !isConnected {
                Divider()
                Button("从列表移除") { model.forget(mic) }
            }
        }
    }
}

struct PanelView: View {
    @ObservedObject var model: MicModel
    @ObservedObject var login: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("麦克风优先顺序").font(.headline)
                Text("拖动排序，自动使用最靠前的已连接麦克风").font(.caption).foregroundColor(.secondary)
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)

            List {
                ForEach(Array(model.mics.enumerated()), id: \.element.id) { index, mic in
                    MicRow(mic: mic, rank: index + 1, model: model)
                        .listRowSeparator(.hidden)
                }
                .onMove { model.move(from: $0, to: $1) }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .frame(height: min(CGFloat(max(model.mics.count, 1)) * 32 + 20, 380))

            if model.manualUID != nil {
                HStack {
                    Text("当前是手动选择的麦克风").font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Button("恢复自动") { model.useBest() }.controlSize(.small)
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
            }

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Toggle("在菜单栏显示麦克风名字", isOn: $model.showName)
                Toggle("登录时自动启动", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                if let message = login.message {
                    Text(message).font(.caption).foregroundColor(.red)
                }
                HStack {
                    Spacer()
                    Button("退出") { NSApp.terminate(nil) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(width: 340)
    }
}

final class LoginItem: ObservableObject {
    @Published var enabled = false
    @Published var message: String?

    func refresh() { enabled = SMAppService.mainApp.status == .enabled }

    func set(_ on: Bool) {
        message = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "设置失败：\(error.localizedDescription)"
        }
        refresh()
        if on, SMAppService.mainApp.status == .requiresApproval {
            message = "请在“系统设置 > 通用 > 登录项”里允许 MicBar"
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = MicModel()
    private let login = LoginItem()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var showNameObserver: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "MicBar"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.imagePosition = .imageLeading

        let host = NSHostingController(rootView: PanelView(model: model, login: login))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        model.onUpdate = { [weak self] in self?.updateIcon() }
        showNameObserver = model.$showName.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateIcon() }
        model.start()
    }

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let mic = model.current
        let name = mic?.name ?? "没有麦克风"
        let image = NSImage(systemSymbolName: mic?.symbol ?? "mic.slash", accessibilityDescription: name)
            ?? NSImage(systemSymbolName: "mic.fill", accessibilityDescription: name)
        image?.isTemplate = true
        button.image = image
        button.title = model.showName ? " " + (mic?.shortName ?? "无") : ""
        button.toolTip = "当前麦克风：\(name)"
        button.setAccessibilityLabel("当前麦克风：\(name)")
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            login.refresh()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
