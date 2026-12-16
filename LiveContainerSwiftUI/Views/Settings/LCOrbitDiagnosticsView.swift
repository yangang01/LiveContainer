import SwiftUI

struct LCOrbitDiagnosticsView: View {
    private enum Log: String, CaseIterable, Identifiable {
        case runtime = "微珠运行"
        case tweaks = "模块加载"

        var id: Self { self }
        var isAudit: Bool { self == .tweaks }
        var fileName: String { isAudit ? "LCOrbit-Tweaks.json" : "LCOrbit-Runtime.json" }
    }

    private struct Event: Identifiable {
        let id: Int
        let name: String
        let timestamp: Date?
        let context: String
        let details: String?

        init(id: Int, record: [String: Any]) {
            self.id = id
            name = record["event"] as? String ?? "日志事件"
            timestamp = (record["timestamp"] as? String).flatMap {
                try? Date.ISO8601FormatStyle().parse($0)
            }
            switch record["context"] as? String {
            case "lc-host": context = "LiveContainer"
            case "guest": context = "Guest"
            case let context?: self.context = context
            default: context = ""
            }
            if let message = record["details"] as? String {
                details = message
            } else if let audit = record["details"] as? [String: Any],
                      let lines = audit["lines"] as? [String] {
                details = lines.joined(separator: "\n")
            } else if let payload = record["details"], JSONSerialization.isValidJSONObject(payload),
                      let json = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                details = String(decoding: json, as: UTF8.self)
            } else {
                details = nil
            }
        }
    }

    private struct Export: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @State private var log = Log.runtime
    @State private var data = Data()
    @State private var events: [Event] = []
    @State private var visibleCount = 50
    @State private var uikitDiagnostics = false
    @State private var clearing: Log?
    @State private var export: Export?
    @State private var error: String?
    @State private var showRawLog = false

    var body: some View {
        List {
            Section {
                Picker("日志类型", selection: $log) {
                    ForEach(Log.allCases) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Toggle("记录 Guest UIKit 布局", isOn: Binding(get: { uikitDiagnostics }, set: { enabled in
                    LCOrbitSetUIKitDiagnosticsEnabled(enabled)
                    uikitDiagnostics = LCOrbitUIKitDiagnosticsEnabled()
                    if uikitDiagnostics != enabled { error = "无法更改 UIKit 诊断设置。" }
                    reload()
                }))
            } footer: {
                Text("开启后重新打开目标多任务 App。记录窗口、控件类型和布局尺寸。")
            }

            Section {
                if events.isEmpty {
                    Text("暂无日志记录").foregroundStyle(.secondary)
                }
                ForEach(events.prefix(visibleCount)) { event in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.name)
                        HStack(spacing: 8) {
                            if let date = event.timestamp {
                                Text(date, format: .dateTime.month().day().hour().minute().second())
                            }
                            if !event.context.isEmpty { Text(event.context) }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        if let details = event.details, !details.isEmpty {
                            DisclosureGroup("详情") {
                                Text(details)
                                    .font(.footnote.monospaced())
                                    .textSelection(.enabled)
                            }
                            .font(.footnote)
                        }
                    }
                }
                if events.count > visibleCount {
                    Button("显示更早的记录") { visibleCount += 50 }
                }
            } header: {
                Text("最近事件")
            } footer: {
                if log.isAudit {
                    Text("模块加载是当前进程的加载状态审计。未观察到的模块可能由其他 App 加载，名称匹配的条目需要进一步核对来源。")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("诊断")
        .navigationBarTitleDisplayMode(.inline)
        .background {
            NavigationLink(isActive: $showRawLog) {
                ScrollView {
                    Text(String(decoding: data, as: UTF8.self))
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("原始日志")
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                EmptyView()
            }
            .hidden()
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        if log.isAudit { LCOrbitRefreshTweakAudit() }
                        reload()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    Button {
                        showRawLog = true
                    } label: {
                        Label("查看原始日志", systemImage: "doc.text")
                    }
                    Button { exportLog() } label: {
                        Label("导出 JSON", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) { clearing = log } label: {
                        Label("清空当前日志", systemImage: "trash")
                    }
                } label: {
                    Label("日志操作", systemImage: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            uikitDiagnostics = LCOrbitUIKitDiagnosticsEnabled()
            reload()
        }
        .onChange(of: log) { _ in
            visibleCount = 50
            reload()
        }
        .confirmationDialog("清空日志？", isPresented: Binding(get: { clearing != nil },
                                                               set: { if !$0 { clearing = nil } }),
                            titleVisibility: .visible, presenting: clearing) { type in
            Button("清空\(type.rawValue)日志", role: .destructive) {
                LCOrbitClearDiagnosticLog(type.isAudit)
                reload()
            }
        }
        .alert("诊断", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("确定") { error = nil }
        } message: {
            Text(error ?? "")
        }
        .sheet(item: $export) { file in
            LCOrbitLogShareSheet(url: file.url)
        }
    }

    private func reload() {
        data = LCOrbitReadDiagnosticLog(log.isAudit)
        let document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let records = document?["events"] as? [[String: Any]] ?? []
        events = records.enumerated().reversed().map { Event(id: $0.offset, record: $0.element) }
    }

    private func exportLog() {
        guard !data.isEmpty else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let url = directory.appendingPathComponent(log.fileName)
            try data.write(to: url, options: .atomic)
            export = Export(url: url)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            self.error = "无法准备诊断日志：\(error.localizedDescription)"
        }
    }
}

private struct LCOrbitLogShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
