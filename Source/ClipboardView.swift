import SwiftUI

final class ClipboardViewModel: ObservableObject {
    @Published var results: [ClipboardEntry] = []
    @Published var selected: UUID?
    @Published var searching = false
    @Published var query = ""
    @Published var category: ClipboardCategory = .all
    @Published var allEntriesCount = 0
    @Published var lifetimeLabel = "仅内存 · 8 小时"
    @Published var directPaste = false
    @Published var navigationReady = true
    @Published var message = ""
    var onSearch: () -> Void = {}
    var onQuery: (String) -> Void = { _ in }
    var onCategory: (ClipboardCategory) -> Void = { _ in }
    var onSelect: (ClipboardEntry, Bool) -> Void = { _, _ in }
    var onRemove: (ClipboardEntry) -> Void = { _ in }
    var onClear: () -> Void = {}
    var onClose: () -> Void = {}

    var selectedEntry: ClipboardEntry? {
        results.first { $0.id == selected }
    }

    func refresh(_ entries: [ClipboardEntry], reset: Bool = false) {
        allEntriesCount = entries.count
        let scoped = category == .all ? entries : entries.filter { $0.category == category }
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let index = reset ? 0 : results.firstIndex { $0.id == selected } ?? 0
        results = terms.isEmpty ? scoped : scoped.filter { $0.matches(terms) }
        if reset || !results.contains(where: { $0.id == selected }) {
            selected = results.isEmpty ? nil : results[min(index, results.count - 1)].id
        }
    }

    func move(_ delta: Int) {
        guard !results.isEmpty else { return }
        let index = results.firstIndex { $0.id == selected } ?? 0
        selected = results[SelectionMath.moved(index, by: delta, count: results.count)].id
    }
}

struct ClipboardView: View {
    @ObservedObject var model: ClipboardViewModel
    @State private var hovering: UUID?
    @State private var confirming = false
    @Namespace private var clipboardNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            filterToolbar
            hairline
            if model.results.isEmpty {
                emptyState
            } else {
                HStack(spacing: 0) {
                    entryList
                        .frame(width: 274)
                    Rectangle()
                        .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
                        .frame(width: 0.5)
                    previewPane
                }
            }
            hairline
            footer
        }
        .background(opaque ? Color(nsColor: .windowBackgroundColor) : .clear)
        .overlay {
            GlassPanelBorder(cornerRadius: 24, isDark: isDark, circular: true)
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
            .frame(height: 0.5)
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if model.searching {
                    NativeSwitcherSearchField(query: model.query, placeholder: "搜索剪贴板历史…", fontSize: 14, onChange: model.onQuery)
                        .frame(height: 22)
                    if !model.query.isEmpty {
                        Button { model.query = ""; model.onQuery("") } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }.buttonStyle(.plain).accessibilityLabel("清空搜索")
                    }
                } else {
                    Button(action: model.onSearch) {
                        HStack {
                            Text("搜索剪贴板历史…")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                            Spacer()
                            KeycapBadge(text: "⌘F", isDark: isDark, size: 10.5)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isDark ? Color.white.opacity(model.searching ? 0.10 : 0.06)
                                 : Color.black.opacity(model.searching ? 0.075 : 0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isDark ? Color.white.opacity(model.searching ? 0.22 : 0.11)
                                         : Color.black.opacity(model.searching ? 0.16 : 0.08),
                                  lineWidth: 0.6)
            )
            actionButton("xmark.circle.fill", "关闭", model.onClose)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var filterToolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("跃窗")
                    .font(.system(size: 13, weight: .semibold))
                KeycapBadge(text: "⌥4", isDark: isDark, size: 10)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                ForEach(ClipboardCategory.allCases) { category in
                    categoryPill(category)
                }
            }

            Spacer(minLength: 8)

            Text(model.lifetimeLabel)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(
                    Capsule(style: .continuous)
                        .fill(isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08), lineWidth: 0.6)
                )
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 11)
    }

    private func categoryPill(_ category: ClipboardCategory) -> some View {
        let active = model.category == category
        let foreground: Color = active ? (isDark ? Color.black.opacity(0.88) : .primary) : .secondary
        let badgeFill: Color = active ? Color.black.opacity(isDark ? 0.12 : 0.08) : Color.primary.opacity(0.08)
        let inactiveFill: Color = isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)
        let border: Color = active ? .clear : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07))
        return Button { model.onCategory(category) } label: {
            HStack(spacing: 4) {
                Text(category.label)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                if category == .all && model.allEntriesCount > 0 {
                    Text("\(model.allEntriesCount)")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule(style: .continuous).fill(badgeFill))
                }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background {
                if active {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.93))
                        .shadow(color: Color.black.opacity(isDark ? 0.20 : 0.08), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "clipboardCategoryPill", in: clipboardNamespace)
                } else {
                    Capsule(style: .continuous)
                        .fill(inactiveFill)
                        .overlay(Capsule(style: .continuous).strokeBorder(border, lineWidth: 0.5))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.16), value: model.category)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: model.query.isEmpty && model.category == .all ? "clipboard" : "magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text(model.query.isEmpty && model.category == .all ? "还没有复制记录" : "没找到匹配的内容")
                .font(.system(size: 14, weight: .semibold))
            Text(model.query.isEmpty && model.category == .all
                 ? "复制文字、图片或文件后，按 ⌥4 在这里查看。"
                 : "试试切换分类或输入其他关键字。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var entryList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(model.results) { entry in
                        row(entry)
                            .id(entry.id)
                            .transition(reduceMotion ? .identity : .asymmetric(
                                insertion: .opacity,
                                removal: .opacity.combined(with: .scale(scale: 0.95))
                            ))
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.12), value: model.results.map(\.id))
                .padding(10)
            }
            .onChange(of: model.selected) { _, target in
                if let target { proxy.scrollTo(target) }
            }
        }
    }

    private func row(_ entry: ClipboardEntry) -> some View {
        let selected = entry.id == model.selected
        let hovered = hovering == entry.id
        return Button {
            if model.selected == entry.id {
                model.onSelect(entry, false)
            } else {
                model.selected = entry.id
            }
        } label: {
            HStack(spacing: 10) {
                if let thumbnail = entry.thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(.primary.opacity(0.10), lineWidth: 0.5)
                        )
                } else {
                    Image(systemName: entry.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(entry.category == .link ? Color.teal : Color.primary.opacity(0.8))
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
                        )
                }

                VStack(alignment: .leading, spacing: 3) {
                    if entry.category == .link {
                        HStack(spacing: 4) {
                            Image(systemName: "link").font(.system(size: 9, weight: .semibold))
                            Text("链接").font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(Color.teal)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.teal.opacity(isDark ? 0.18 : 0.12), in: Capsule())
                    }
                    Text(verbatim: entry.title)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    HStack(spacing: 5) {
                        if !entry.source.isEmpty {
                            Text(verbatim: entry.source).lineLimit(1)
                            Text("·")
                        }
                        Text(relativeTime(entry.copied))
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if selected {
                    SwitcherSelectionBackdrop(cornerRadius: 11, isDark: isDark, selected: true)
                        .matchedGeometryEffect(id: "clipboardSelectedRow", in: clipboardNamespace)
                } else if hovered {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.04))
                }
            }
            .animation(reduceMotion ? nil : .interpolatingSpring(stiffness: 420, damping: 30), value: model.selected)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovering = entry.id } else if hovering == entry.id { hovering = nil }
        }
        .contextMenu {
            Button(model.directPaste ? "粘贴回原窗口" : "复制") { model.onSelect(entry, false) }
            Button("仅复制") { model.onSelect(entry, true) }
            Divider()
            Button("从历史中移除", role: .destructive) { model.onRemove(entry) }
        }
    }

    @ViewBuilder private var previewPane: some View {
        if let entry = model.selectedEntry {
            VStack(spacing: 0) {
                // Metadata header
                HStack(spacing: 6) {
                    Text(entry.kind)
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("·").foregroundStyle(.tertiary)
                    Text(entry.detailSummary)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if !entry.source.isEmpty {
                        Text("·").foregroundStyle(.tertiary)
                        Text("来自 \(entry.source)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(entry.copied, format: .dateTime.hour().minute())
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

                // Rich content preview container
                ScrollView {
                    previewContent(for: entry)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .id(entry.id)
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 4)))
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: entry.id)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isDark ? Color.black.opacity(0.28) : Color.white.opacity(0.55))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.08), lineWidth: 0.6)
                )
                .padding(.horizontal, 16)

                // Action bar
                HStack(spacing: 8) {
                    Spacer()
                    Button { model.onSelect(entry, false) } label: {
                        HStack(spacing: 5) {
                            Text("↵")
                                .font(.system(size: 11, weight: .bold))
                            Text(model.directPaste ? "粘贴回原窗口" : "复制到剪贴板")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(isDark ? Color.black.opacity(0.88) : Color.white)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.94) : Color.primary.opacity(0.88))
                        )
                    }.buttonStyle(.plain)

                    Button { model.onSelect(entry, true) } label: {
                        HStack(spacing: 5) {
                            Text("⌥↵")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("仅复制")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 0.6)
                        )
                    }.buttonStyle(.plain)

                    Button { model.onRemove(entry) } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                            .background(
                                Circle()
                                    .fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.09), lineWidth: 0.6)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("从历史中移除")
                    .help("从历史中移除")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("选择一条记录查看预览")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func previewContent(for entry: ClipboardEntry) -> some View {
        switch entry.content {
        case .text(let string):
            let display = string.count > 4000 ? String(string.prefix(4000)) + "\n…" : string
            if entry.looksLikeCode {
                Text(verbatim: display)
                    .font(.system(size: 12, design: .monospaced))
                    .lineSpacing(3)
                    .textSelection(.enabled)
            } else {
                Text(verbatim: display)
                    .font(.system(size: 13))
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }
        case .image:
            if let image = entry.previewImage ?? entry.thumbnail {
                HStack {
                    Spacer(minLength: 0)
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Spacer(minLength: 0)
                }
            }
        case .files(let urls):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(urls.prefix(20).enumerated()), id: \.offset) { _, url in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable()
                            .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: url.lastPathComponent)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1)
                            Text(verbatim: url.deletingLastPathComponent().path)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
            }
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let elapsed = max(0, Int(Date().timeIntervalSince(date)))
        if elapsed < 60 { return "刚刚" }
        if elapsed < 3600 { return "\(elapsed / 60) 分钟前" }
        if elapsed < 86400 { return "\(elapsed / 3600) 小时前" }
        return "\(elapsed / 86400) 天前"
    }

    private func actionButton(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).help(label)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if confirming {
                Text("清空跃窗的全部历史？")
                Button("取消") { confirming = false }
                Button("清空", role: .destructive) { confirming = false; model.onClear() }
            } else {
                Text("\(model.results.count) 条记录").monospacedDigit()
                Button("清空历史") { confirming = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(model.results.isEmpty && model.query.isEmpty)
                Spacer()
                if !model.message.isEmpty {
                    Text(model.message)
                } else if model.navigationReady || model.searching {
                    HStack(spacing: 10) {
                        HStack(spacing: 4) { KeycapBadge(text: "↑↓", isDark: isDark, size: 10); Text("选择") }
                        HStack(spacing: 4) { KeycapBadge(text: "↵", isDark: isDark, size: 10); Text(model.directPaste ? "粘贴" : "复制") }
                        HStack(spacing: 4) { KeycapBadge(text: "Esc", isDark: isDark, size: 10); Text("关闭") }
                    }
                } else {
                    Text("快捷键已被占用，请用鼠标选择")
                }
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .frame(height: 36)
    }
}
