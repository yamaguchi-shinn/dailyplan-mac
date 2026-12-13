import SwiftUI
import UniformTypeIdentifiers

struct JSONFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct TransferView: View {
    @EnvironmentObject var store: PlanStore
    enum ImportTarget { case plan, completions }
    @State private var importTarget: ImportTarget?
    @State private var showImporter = false
    @State private var exportFile: JSONFile?
    @State private var exportName = ""
    @State private var preview: ImportPreview?
    @State private var fileName = ""
    @State private var validationErrors: [String]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("导入／导出").font(.largeTitle.weight(.semibold))
                Text("计划文件由你选择后在本机读取，不会上传，也不会自动读取聊天。完成记录单独保存，导入计划不会覆盖打勾记录。")
                    .foregroundStyle(.secondary)

                current
                Divider()
                importSection
                Divider()
                exportSection
            }.padding(28).frame(maxWidth: 760, alignment: .leading)
        }
        .background(.regularMaterial)
        // 同一个视图上多个 fileImporter／fileExporter 只有最后一个生效，所以各只用一个
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            // importTarget 在面板关闭后仍保留，这里读取并使用
            switch importTarget {
            case .plan: handleImport(result)
            case .completions:
                guard case .success(let url) = result else { return }
                read(url) { store.importCompletions($0) }
            case nil: break
            }
        }
        .fileExporter(isPresented: Binding(get: { exportFile != nil }, set: { if !$0 { exportFile = nil } }),
                      document: exportFile, contentType: .json, defaultFilename: exportName) { _ in }
    }

    private var current: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("当前计划").font(.headline)
            if store.hasPlan {
                let p = store.plan
                Text("\(p.projects.count) 个项目 · \(p.tasks.count) 个指定日期任务 · \(p.recurringTasks.count) 条重复规则")
                if let r = p.dateRange { Text("日期范围：\(r.lowerBound) ～ \(r.upperBound)").foregroundStyle(.secondary) }
                Text("已保存完成记录 \(store.completions.count) 条").foregroundStyle(.secondary)
            } else {
                Text("尚未导入计划。").foregroundStyle(.secondary)
            }
            if let s = store.lastImportSummary { Label(s, systemImage: "checkmark.circle").foregroundStyle(sage) }
        }
    }

    private var importSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("导入计划").font(.headline)
            Button { importTarget = .plan; showImporter = true } label: { Label("选择 JSON 计划文件…", systemImage: "doc.badge.plus") }

            if let errs = validationErrors {
                VStack(alignment: .leading, spacing: 4) {
                    Label("“\(fileName)” 校验未通过，未做任何修改（\(errs.count) 处）", systemImage: "xmark.octagon")
                        .foregroundStyle(.red).font(.callout.weight(.medium))
                    ForEach(Array(errs.prefix(30).enumerated()), id: \.offset) { Text("• " + $0.element).font(.callout) }
                    if errs.count > 30 { Text("… 另有 \(errs.count - 30) 处").foregroundStyle(.secondary) }
                }
            }
            if let pv = preview { previewView(pv) }
            if store.canRestorePrevious {
                Button("恢复上一个有效版本", systemImage: "arrow.uturn.backward") { store.restorePrevious() }
                    .controlSize(.small)
            }
        }
    }

    private func previewView(_ pv: ImportPreview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导入预览 · \(fileName)").font(.subheadline.weight(.semibold))
            let incoming = pv.incoming
            if pv.isFirstImport {
                Text("\(incoming.projects.count) 个项目 · \(incoming.tasks.count + incoming.recurringTasks.count) 个任务／规则"
                     + (incoming.dateRange.map { " · \($0.lowerBound) ～ \($0.upperBound)" } ?? ""))
            }
            HStack(spacing: 16) {
                ForEach([ChangeCategory.added, .modified, .moved, .cancelled, .conflict, .keptLocal, .unchanged], id: \.self) { c in
                    VStack { Text("\(pv.count(c))").font(.title3.monospacedDigit()); Text(c.rawValue).font(.caption2) }
                        .foregroundStyle(pv.count(c) == 0 ? .tertiary : .primary)
                }
            }
            if pv.retainedCount > 0 {
                Text("文件中没有的 \(pv.retainedCount) 项会保留，不会被删除；只有明确标为 cancelled 才取消。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            let visible = pv.changes.filter { $0.category != .unchanged }
            if !visible.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(visible.prefix(60)) { change in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(change.category.rawValue).font(.caption).padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(badge(change.category).opacity(0.18), in: Capsule())
                                Text("\(change.kind.rawValue) · \(change.title)").lineLimit(1)
                                Spacer()
                                if change.category == .conflict, let i = pv.changes.firstIndex(of: change) {
                                    Picker("", selection: Binding(get: { preview?.changes[i].decision ?? .keepLocal },
                                                                  set: { preview?.changes[i].decision = $0 })) {
                                        Text("保留本地").tag(ImportDecision.keepLocal)
                                        Text("使用导入").tag(ImportDecision.useImported)
                                    }.pickerStyle(.segmented).frame(width: 190).labelsHidden()
                                }
                            }
                            if !change.fields.isEmpty {
                                Text(change.fields.joined(separator: "；")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }.padding(.vertical, 6)
                        Divider()
                    }
                    if visible.count > 60 { Text("… 另有 \(visible.count - 60) 项").font(.caption).foregroundStyle(.secondary) }
                }
            }
            HStack {
                Button("确认导入") {
                    if let pv = preview { store.applyImport(pv) }
                    preview = nil
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!pv.hasEffect && !pv.isFirstImport)
                Button("取消") { preview = nil }
                if !pv.hasEffect && !pv.isFirstImport { Text("没有需要写入的变化。").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(14).background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }

    private func badge(_ c: ChangeCategory) -> Color {
        switch c {
        case .added: return .green
        case .modified, .moved: return .blue
        case .cancelled: return .gray
        case .conflict: return .orange
        default: return .secondary
        }
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导出与备份").font(.headline)
            HStack {
                Button { if let d = store.exportPlan() { exportName = "计划-\(PlanDate.todayKey)"; exportFile = JSONFile(data: d) } } label: {
                    Label("导出计划…", systemImage: "square.and.arrow.up")
                }.disabled(!store.hasPlan)
                Button { if let d = store.exportCompletions() { exportName = "完成记录-\(PlanDate.todayKey)"; exportFile = JSONFile(data: d) } } label: {
                    Label("导出完成记录备份…", systemImage: "externaldrive")
                }
                Button { importTarget = .completions; showImporter = true } label: { Label("导入完成记录备份…", systemImage: "externaldrive.badge.plus") }
            }
            Text("计划与完成记录是两个独立文件。导入完成记录备份只会补充缺少的记录，不会删除现有记录。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: 文件处理

    private func handleImport(_ result: Result<URL, Error>) {
        preview = nil; validationErrors = nil
        switch result {
        case .failure(let e): store.errorMessage = "无法打开文件：\(e.localizedDescription)"
        case .success(let url):
            fileName = url.lastPathComponent
            read(url) { data in
                switch store.previewImport(data) {
                case .success(let pv): preview = pv
                case .failure(let e): validationErrors = e.messages
                }
            }
        }
    }

    private func read(_ url: URL, _ use: (Data) -> Void) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { use(try Data(contentsOf: url)) } catch { store.errorMessage = "无法读取文件：\(error.localizedDescription)" }
    }
}
