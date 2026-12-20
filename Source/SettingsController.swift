import AppKit

/// Native settings write AppPreferences directly.
final class SettingsController: NSObject, NSWindowDelegate, NSTextViewDelegate {
    var onPreferencesChanged: (() -> Void)?
    var onPreview: (() -> Void)?
    var onOpenWindows: (() -> Void)?
    var onReconnectKeyboard: (() -> Void)?
    var shortcutStatus = "正在检查" {
        didSet { shortcutStatusLabel.stringValue = shortcutStatus }
    }
    private let clipboardStatusLabel = NSTextField(labelWithString: "")
    var clipboardStatus = "" {
        didSet { clipboardStatusLabel.stringValue = clipboardStatus }
    }
    var generalStatus = "" {
        didSet {
            generalStatusLabel.stringValue = generalStatus
            generalStatusLabel.isHidden = generalStatus.isEmpty
        }
    }

    private enum Page: Int, CaseIterable {
        case appearance, controls, clipboard, general, exceptions
        var title: String { ["外观", "控制", "剪贴板", "通用", "例外"][rawValue] }
        var symbol: String { ["rectangle.3.group", "keyboard", "doc.on.clipboard", "gearshape", "line.3.horizontal.decrease.circle"][rawValue] }
        var subtitle: String {
            ["选择窗口列表的布局与显示方式。", "设置快捷键、选择方式与窗口范围。",
             "按 ⌥4 在当前窗口上方查看最近复制的内容。", "管理启动方式、菜单栏与系统权限。", "在窗口列表中排除指定应用。"][rawValue]
        }
    }

    private let preferences: AppPreferences
    private var window: NSWindow?
    private var selectedPage: Page = .appearance
    private var pages: [Page: NSStackView] = [:]
    private var navigationButtons: [Page: SettingsSidebarButton] = [:]
    private var currentPageConstraints: [NSLayoutConstraint] = []
    private let document = SettingsDocumentView()
    private let scrollView = NSScrollView()
    private let pageTitle = NSTextField(labelWithString: "外观")
    private let pageSubtitle = NSTextField(labelWithString: "")
    private let shortcutStatusLabel = NSTextField(labelWithString: "正在检查")
    private let generalStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let accessibilityStatus = NSTextField(labelWithString: "")
    private let screenRecordingStatus = NSTextField(labelWithString: "")
    private let accessibilityButton = NSButton(title: "前往设置…", target: nil, action: nil)
    private let screenRecordingButton = NSButton(title: "前往设置…", target: nil, action: nil)
    private let exceptionsEditor = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 218))
    private var exceptionsScrollView: SettingsTextEditorScrollView?
    private let runningAppsPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private var runningAppBundleIDs: [String] = []
    private var actions: [String: () -> Void] = [:]
    private var refreshers: [() -> Void] = []
    private var bindingSequence = 0
    private var refreshing = false
    private var appearancePreview: SettingsStyleCardsView?

    init(preferences: AppPreferences) {
        self.preferences = preferences
        super.init()
    }

    func show() {
        if window == nil { buildWindow() }
        refresh()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        guard window != nil else { return }
        refreshing = true
        for refresh in refreshers { refresh() }
        accessibilityStatus.stringValue = AppPermissions.accessibility ? "已允许" : "尚未允许"
        accessibilityStatus.textColor = AppPermissions.accessibility ? .systemGreen : .secondaryLabelColor
        screenRecordingStatus.stringValue = AppPermissions.screenRecording ? "已允许" : "尚未允许"
        screenRecordingStatus.textColor = AppPermissions.screenRecording ? .systemGreen : .secondaryLabelColor
        accessibilityButton.title = AppPermissions.accessibility ? "查看设置…" : "前往授权…"
        screenRecordingButton.title = AppPermissions.screenRecording ? "查看设置…" : "前往授权…"
        shortcutStatusLabel.stringValue = shortcutStatus
        generalStatusLabel.stringValue = generalStatus
        generalStatusLabel.isHidden = generalStatus.isEmpty
        if window?.firstResponder !== exceptionsEditor {
            exceptionsEditor.string = preferences.excludedBundleIDs.joined(separator: "\n")
        }
        appearancePreview?.needsDisplay = true
        refreshing = false
    }

    func snapshot(to url: URL) throws {
        guard let view = window?.contentView else { throw NSError(domain: "WindowHop.Settings", code: 1) }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw NSError(domain: "WindowHop.Settings", code: 2) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw NSError(domain: "WindowHop.Settings", code: 3) }
        try png.write(to: url, options: .atomic)
    }

    private func buildWindow() {
        let settingsWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 620),
                                      styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                      backing: .buffered, defer: false)
        settingsWindow.title = "跃窗 WindowHop · 设置"
        settingsWindow.titleVisibility = .hidden
        settingsWindow.titlebarAppearsTransparent = true
        settingsWindow.isReleasedWhenClosed = false
        settingsWindow.isRestorable = false
        settingsWindow.minSize = NSSize(width: 760, height: 560)
        settingsWindow.delegate = self
        settingsWindow.center()
        window = settingsWindow

        let root = NSView()
        settingsWindow.contentView = root
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .active
        let divider = NSBox()
        divider.boxType = .separator
        let main = NSView()
        for view in [sidebar, divider, main] {
            root.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 156),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            main.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            main.topAnchor.constraint(equalTo: root.topAnchor),
            main.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            main.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        buildSidebar(in: sidebar)
        buildMain(in: main)
        pages[.appearance] = makeAppearancePage()
        pages[.controls] = makeControlsPage()
        pages[.clipboard] = makeClipboardPage()
        pages[.general] = makeGeneralPage()
        pages[.exceptions] = makeExceptionsPage()
        selectPage(.appearance)
        refresh()
    }

    private func buildSidebar(in sidebar: NSView) {
        let brand = vertical(spacing: 5)
        let title = NSTextField(labelWithString: "跃窗")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        brand.addArrangedSubview(title)
        let english = text("WindowHop", size: 11)
        brand.addArrangedSubview(english)
        sidebar.addSubview(brand)
        brand.translatesAutoresizingMaskIntoConstraints = false

        let navigation = vertical(spacing: 4)
        for page in Page.allCases {
            let button = SettingsSidebarButton(title: page.title, symbol: page.symbol)
            button.tag = page.rawValue
            button.target = self
            button.action = #selector(pageClicked(_:))
            button.setAccessibilityLabel(page.title)
            addFullWidth(button, to: navigation)
            button.heightAnchor.constraint(equalToConstant: 36).isActive = true
            navigationButtons[page] = button
        }
        sidebar.addSubview(navigation)
        navigation.translatesAutoresizingMaskIntoConstraints = false
        let help = text("按住快捷键选择窗口\n松开修饰键完成切换", size: 10)
        sidebar.addSubview(help)
        help.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            brand.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 20),
            brand.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 21),
            navigation.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 10),
            navigation.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -10),
            navigation.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 27),
            help.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 18),
            help.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14),
            help.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -18)
        ])
    }

    private func buildMain(in main: NSView) {
        let header = vertical(spacing: 7)
        pageTitle.font = .systemFont(ofSize: 24, weight: .semibold)
        pageSubtitle.font = .systemFont(ofSize: 12)
        pageSubtitle.textColor = .secondaryLabelColor
        header.addArrangedSubview(pageTitle)
        header.addArrangedSubview(pageSubtitle)
        main.addSubview(header)
        header.translatesAutoresizingMaskIntoConstraints = false

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = document
        document.translatesAutoresizingMaskIntoConstraints = false
        main.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let footer = NSView()
        let separator = NSBox()
        separator.boxType = .separator
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.alignment = .centerY
        let preview = NSButton(title: "预览外观", target: self, action: #selector(previewClicked))
        preview.bezelStyle = .rounded
        preview.toolTip = "使用示例窗口预览当前外观设置"
        let openWindows = NSButton(title: "打开窗口列表", target: self, action: #selector(openWindowsClicked))
        openWindows.bezelStyle = .rounded
        openWindows.keyEquivalent = "\r"
        buttons.addArrangedSubview(preview)
        buttons.addArrangedSubview(openWindows)
        main.addSubview(footer)
        footer.addSubview(separator)
        footer.addSubview(buttons)
        for view in [footer, separator, buttons] { view.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 27),
            header.trailingAnchor.constraint(equalTo: main.trailingAnchor, constant: -26),
            header.topAnchor.constraint(equalTo: main.topAnchor, constant: 23),
            scrollView.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 18),
            scrollView.bottomAnchor.constraint(equalTo: footer.topAnchor),
            document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            footer.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: main.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 64),
            separator.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
            separator.topAnchor.constraint(equalTo: footer.topAnchor),
            buttons.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -24),
            buttons.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])
    }

    private func makeAppearancePage() -> NSStackView {
        let page = vertical(spacing: 20)
        let styleSection = vertical(spacing: 10)
        let styleHeading = NSTextField(labelWithString: "显示样式")
        styleHeading.font = .systemFont(ofSize: 12, weight: .semibold)
        styleHeading.textColor = .secondaryLabelColor
        styleSection.addArrangedSubview(styleHeading)
        let cards = SettingsStyleCardsView(preferences: preferences) { [weak self] style in
            guard let self else { return }
            self.preferences.appearanceStyle = style
            self.onPreferencesChanged?()
        }
        appearancePreview = cards
        addFullWidth(cards, to: styleSection)
        cards.heightAnchor.constraint(equalToConstant: 128).isActive = true
        addFullWidth(styleSection, to: page)

        let layout = group(title: "窗口列表")
        addFullWidth(segmentedRow("大小", labels: ["小", "中", "大", "自动"],
            values: ["small", "medium", "large", "auto"], get: { self.preferences.appearanceSize },
            set: { self.preferences.appearanceSize = $0 }), to: layout)
        addFullWidth(segmentedRow("主题", labels: ["跟随系统", "浅色", "深色"],
            values: ["system", "light", "dark"], get: { self.preferences.appearanceTheme },
            set: { self.preferences.appearanceTheme = $0 }), to: layout)
        addFullWidth(pickerRow("显示位置", labels: ["当前窗口所在屏幕", "鼠标所在屏幕", "主屏幕"],
            values: ["active", "mouse", "main"], get: { self.preferences.panelScreen },
            set: { self.preferences.panelScreen = $0 }), to: layout)
        addFullWidth(layout, to: page)

        let titles = group(title: "标题与预览")
        addFullWidth(pickerRow("标题内容", labels: ["窗口标题", "应用名称", "应用名称与窗口标题"],
            values: ["window", "app", "both"], get: { self.preferences.titleDisplay },
            set: { self.preferences.titleDisplay = $0 }), to: titles)
        addFullWidth(pickerRow("过长时省略", labels: ["开头", "中间", "结尾"],
            values: ["head", "middle", "tail"], get: { self.preferences.titleTruncation },
            set: { self.preferences.titleTruncation = $0 }), to: titles)
        addFullWidth(checkbox("显示窗口缩略图", get: { self.preferences.showThumbnails },
            set: { self.preferences.showThumbnails = $0 }), to: titles)
        addFullWidth(checkbox("预览所选窗口", get: { self.preferences.previewFocusedWindow },
            set: { self.preferences.previewFocusedWindow = $0 }), to: titles)
        addFullWidth(checkbox("显示退出、关闭、最小化和全屏按钮", get: { self.preferences.showWindowControls },
            set: { self.preferences.showWindowControls = $0 }), to: titles)
        addFullWidth(titles, to: page)
        addFullWidth(text("无法生成预览的窗口会显示应用图标。", size: 11), to: page)
        return page
    }

    private func makeControlsPage() -> NSStackView {
        let page = vertical(spacing: 21)
        let keys = group(title: "快捷键")
        addFullWidth(pickerRow("呼出窗口列表", labels: ["⌃ ⌥ Tab", "⌥ Tab", "⌘ Tab"],
            values: ["controlOption", "option", "command"], get: { self.preferences.shortcutMode },
            set: { self.preferences.shortcutMode = $0 }), to: keys)
        let status = horizontal(spacing: 10)
        shortcutStatusLabel.font = .systemFont(ofSize: 11)
        shortcutStatusLabel.textColor = .secondaryLabelColor
        shortcutStatusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        status.addArrangedSubview(shortcutStatusLabel)
        let reconnect = NSButton(title: "重新连接快捷键", target: self, action: #selector(reconnectKeyboardClicked))
        reconnect.bezelStyle = .rounded
        reconnect.controlSize = .small
        status.addArrangedSubview(reconnect)
        addFullWidth(status, to: keys)
        addFullWidth(pickerRow("松开修饰键", labels: ["聚焦所选窗口", "保持窗口列表", "进入搜索"],
            values: ["focus", "hold", "search"], get: { self.preferences.releaseBehavior },
            set: { self.preferences.releaseBehavior = $0 }), to: keys)
        addFullWidth(checkbox("鼠标悬停时选择窗口", get: { self.preferences.mouseHoverEnabled },
            set: { self.preferences.mouseHoverEnabled = $0 }), to: keys)
        addFullWidth(pickerRow("显示延迟", labels: ["立即显示", "100 毫秒", "200 毫秒", "400 毫秒"],
            values: ["0", "100", "200", "400"], get: { String(self.preferences.displayDelay) },
            set: { self.preferences.displayDelay = Int($0) ?? 100 }), to: keys)
        addFullWidth(text("⌥ ` 仅切换当前应用的窗口。Tab / ⇧Tab 向前 / 向后选择，方向键移动，回车确认，Esc 取消。", size: 11), to: keys)
        addFullWidth(keys, to: page)

        let scope = group(title: "窗口范围")
        addFullWidth(pickerRow("应用", labels: ["所有应用", "当前应用", "其他应用"],
            values: ["all", "currentApp", "otherApps"], get: { self.preferences.windowScope },
            set: { self.preferences.windowScope = $0 }), to: scope)
        addFullWidth(pickerRow("屏幕", labels: ["所有屏幕", "当前屏幕"],
            values: ["all", "current"], get: { self.preferences.screenFilter },
            set: { self.preferences.screenFilter = $0 }), to: scope)
        addFullWidth(checkbox("仅当前可见桌面的窗口", get: { self.preferences.currentSpaceOnly },
            set: { self.preferences.currentSpaceOnly = $0 }), to: scope)
        addFullWidth(checkbox("包含已最小化的窗口", get: { self.preferences.includeMinimized },
            set: { self.preferences.includeMinimized = $0 }), to: scope)
        addFullWidth(checkbox("包含已隐藏应用的窗口", get: { self.preferences.includeHidden },
            set: { self.preferences.includeHidden = $0 }), to: scope)
        addFullWidth(checkbox("包含全屏窗口", get: { self.preferences.includeFullscreen },
            set: { self.preferences.includeFullscreen = $0 }), to: scope)
        addFullWidth(checkbox("包含没有窗口的应用", get: { self.preferences.includeWindowlessApps },
            set: { self.preferences.includeWindowlessApps = $0 }), to: scope)
        addFullWidth(scope, to: page)

        let ordering = group(title: "排列顺序")
        addFullWidth(pickerRow("排序", labels: ["最近使用", "应用名称", "窗口标题"],
            values: ["recent", "app", "title"], get: { self.preferences.sortOrder },
            set: { self.preferences.sortOrder = $0 }), to: ordering)
        addFullWidth(checkbox("每个应用只显示一个窗口", get: { self.preferences.groupByApp },
            set: { self.preferences.groupByApp = $0 }), to: ordering)
        addFullWidth(text("每个应用优先显示最近使用的窗口。", size: 11), to: ordering)
        addFullWidth(checkbox("已最小化的窗口放在最后", get: { self.preferences.minimizedAtEnd },
            set: { self.preferences.minimizedAtEnd = $0 }), to: ordering)
        addFullWidth(checkbox("已隐藏应用的窗口放在最后", get: { self.preferences.hiddenAtEnd },
            set: { self.preferences.hiddenAtEnd = $0 }), to: ordering)
        addFullWidth(ordering, to: page)

        let actions = group(title: "窗口操作")
        addFullWidth(text("在窗口列表中，按字母键操作所选窗口，也可右键打开操作菜单。", size: 12), to: actions)
        addFullWidth(shortcutLegend("W", "关闭窗口", "M", "最小化 / 恢复"), to: actions)
        addFullWidth(shortcutLegend("F", "切换全屏", "H", "隐藏应用"), to: actions)
        addFullWidth(shortcutLegend("Q", "退出应用", "S", "搜索窗口"), to: actions)
        addFullWidth(actions, to: page)
        return page
    }

    private func makeClipboardPage() -> NSStackView {
        let page = vertical(spacing: 21)
        let behavior = group(title: "剪贴板历史")
        addFullWidth(checkbox("记录新复制的文字、图片和文件", get: { self.preferences.clipboardEnabled },
            set: { self.preferences.clipboardEnabled = $0 }), to: behavior)
        clipboardStatusLabel.font = .systemFont(ofSize: 12)
        clipboardStatusLabel.textColor = .secondaryLabelColor
        addFullWidth(clipboardStatusLabel, to: behavior)
        addFullWidth(pickerRow("最多保留", labels: ["30 分钟", "8 小时", "7 天"],
            values: ["30m", "8h", "7d"], get: { self.preferences.clipboardRetention },
            set: { self.preferences.clipboardRetention = $0 }), to: behavior)
        addFullWidth(checkbox("选中后直接粘贴到原窗口", get: { self.preferences.clipboardPaste },
            set: { self.preferences.clipboardPaste = $0 }), to: behavior)
        addFullWidth(text("直接粘贴需要辅助功能权限。关闭或未授权时，选中后请按 ⌘V 粘贴。", size: 12), to: behavior)
        addFullWidth(behavior, to: page)
        let keys = group(title: "使用方式")
        addFullWidth(text("按 ⌥4 打开或收起，↑↓ 选择，回车确认，⌥回车只复制，Esc 关闭。", size: 12), to: keys)
        addFullWidth(text("打开后仍可在原窗口打字。按 ⌘F 或点搜索框再输入关键词。", size: 12), to: keys)
        addFullWidth(keys, to: page)
        let privacy = group(title: "隐私")
        addFullWidth(text("仅在本机内存保留最近 100 条，合计最多 32 MB。退出跃窗或关闭记录会清空历史，不影响系统剪贴板。", size: 12), to: privacy)
        addFullWidth(text("跃窗跳过标记为保密或临时的内容。其他应用未标记的密码、验证码等也可能出现在历史中。", size: 12), to: privacy)
        addFullWidth(privacy, to: page)
        return page
    }

    private func makeGeneralPage() -> NSStackView {
        let page = vertical(spacing: 21)
        let behavior = group(title: "启动与菜单栏")
        addFullWidth(checkbox("登录时静默启动跃窗", get: { self.preferences.startAtLogin },
            set: { self.preferences.startAtLogin = $0 }), to: behavior)
        addFullWidth(checkbox("在菜单栏显示图标", get: { self.preferences.showMenuBarIcon },
            set: { self.preferences.showMenuBarIcon = $0 }), to: behavior)
        addFullWidth(text("登录时在后台运行。双击应用图标可随时打开设置。", size: 11), to: behavior)
        generalStatusLabel.font = .systemFont(ofSize: 11)
        generalStatusLabel.textColor = .secondaryLabelColor
        generalStatusLabel.isHidden = generalStatus.isEmpty
        addFullWidth(generalStatusLabel, to: behavior)
        addFullWidth(behavior, to: page)

        let permissions = group(title: "系统权限")
        addFullWidth(permissionRow(title: "辅助功能", detail: "读取窗口、响应快捷键并切换窗口。",
            status: accessibilityStatus, button: accessibilityButton), to: permissions)
        addFullWidth(separator(), to: permissions)
        addFullWidth(permissionRow(title: "屏幕录制", detail: "显示真实窗口缩略图。",
            status: screenRecordingStatus, button: screenRecordingButton), to: permissions)
        accessibilityButton.target = self
        accessibilityButton.action = #selector(accessibilityClicked)
        screenRecordingButton.target = self
        screenRecordingButton.action = #selector(screenRecordingClicked)
        addFullWidth(text("授权后返回设置，状态会自动刷新。", size: 11), to: permissions)
        addFullWidth(permissions, to: page)
        let transfer = group(title: "设置文件")
        let transferButtons = horizontal(spacing: 10)
        let importButton = NSButton(title: "导入设置…", target: self, action: #selector(importSettingsClicked))
        let exportButton = NSButton(title: "导出设置…", target: self, action: #selector(exportSettingsClicked))
        importButton.bezelStyle = .rounded
        exportButton.bezelStyle = .rounded
        transferButtons.addArrangedSubview(importButton)
        transferButtons.addArrangedSubview(exportButton)
        addFullWidth(transferButtons, to: transfer)
        addFullWidth(text("保存或恢复跃窗的外观、快捷键与筛选设置。", size: 11), to: transfer)
        addFullWidth(transfer, to: page)
        return page
    }

    private func makeExceptionsPage() -> NSStackView {
        let page = vertical(spacing: 17)
        addFullWidth(text("以下应用的窗口不会出现在列表中。每行填写一个应用标识符，也可以从运行中的应用添加。", size: 12), to: page)
        let inputScroll = SettingsTextEditorScrollView()
        exceptionsScrollView = inputScroll
        inputScroll.borderType = .lineBorder
        inputScroll.hasVerticalScroller = true
        inputScroll.autohidesScrollers = true
        exceptionsEditor.isRichText = false
        exceptionsEditor.isEditable = true
        exceptionsEditor.isSelectable = true
        exceptionsEditor.allowsUndo = true
        exceptionsEditor.minSize = NSSize(width: 0, height: 218)
        exceptionsEditor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        exceptionsEditor.isAutomaticQuoteSubstitutionEnabled = false
        exceptionsEditor.isAutomaticDashSubstitutionEnabled = false
        exceptionsEditor.isAutomaticSpellingCorrectionEnabled = false
        exceptionsEditor.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        exceptionsEditor.textColor = .labelColor
        exceptionsEditor.backgroundColor = .textBackgroundColor
        exceptionsEditor.textContainerInset = NSSize(width: 10, height: 10)
        exceptionsEditor.isVerticallyResizable = true
        exceptionsEditor.isHorizontallyResizable = false
        exceptionsEditor.autoresizingMask = [.width]
        exceptionsEditor.textContainer?.widthTracksTextView = true
        exceptionsEditor.textContainer?.containerSize = NSSize(width: 460, height: CGFloat.greatestFiniteMagnitude)
        exceptionsEditor.delegate = self
        exceptionsEditor.setAccessibilityLabel("排除应用标识符，每行一个")
        inputScroll.documentView = exceptionsEditor
        addFullWidth(inputScroll, to: page)
        inputScroll.heightAnchor.constraint(equalToConstant: 220).isActive = true
        runningAppsPicker.target = self
        runningAppsPicker.action = #selector(addRunningApp(_:))
        runningAppsPicker.setAccessibilityLabel("从运行中的应用添加例外")
        populateRunningApps()
        addFullWidth(runningAppsPicker, to: page)
        addFullWidth(text("例如：com.apple.finder\n修改后自动保存，下次呼出窗口列表时生效。", size: 11), to: page)
        return page
    }

    private func selectPage(_ page: Page) {
        let shouldAnimate = !document.subviews.isEmpty && selectedPage != page &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        selectedPage = page
        pageTitle.stringValue = page.title
        pageSubtitle.stringValue = page.subtitle
        for (key, button) in navigationButtons { button.isSelected = key == page }
        if shouldAnimate {
            scrollView.contentView.wantsLayer = true
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.15
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            scrollView.contentView.layer?.add(fade, forKey: "settingsPageFade")
        }
        NSLayoutConstraint.deactivate(currentPageConstraints)
        document.subviews.forEach { $0.removeFromSuperview() }
        guard let content = pages[page] else { return }
        document.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        currentPageConstraints = [
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 27),
            content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -27),
            content.topAnchor.constraint(equalTo: document.topAnchor, constant: 3),
            content.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -24)
        ]
        NSLayoutConstraint.activate(currentPageConstraints)
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        if page == .exceptions {
            populateRunningApps()
            window?.contentView?.layoutSubtreeIfNeeded()
            exceptionsScrollView?.synchronizeEditorViewport()
        }
    }

    @objc private func pageClicked(_ sender: NSButton) {
        guard let page = Page(rawValue: sender.tag) else { return }
        window?.makeFirstResponder(nil)
        selectPage(page)
        refresh()
    }

    @objc private func controlChanged(_ sender: NSControl) {
        guard !refreshing, let id = sender.identifier?.rawValue else { return }
        actions[id]?()
        appearancePreview?.needsDisplay = true
        onPreferencesChanged?()
    }

    func textDidChange(_ notification: Notification) {
        guard !refreshing else { return }
        preferences.excludedBundleIDs = normalizedBundleIDs(exceptionsEditor.string)
        onPreferencesChanged?()
    }

    private func normalizedBundleIDs(_ string: String) -> [String] {
        var seen = Set<String>()
        return string.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: ",;")))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func populateRunningApps() {
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && $0.bundleIdentifier != nil
        }.sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
        var seen = Set<String>()
        let unique = apps.filter { seen.insert($0.bundleIdentifier!).inserted }
        runningAppBundleIDs = unique.compactMap { $0.bundleIdentifier }
        runningAppsPicker.removeAllItems()
        runningAppsPicker.addItem(withTitle: "从运行中的应用添加…")
        for app in unique { runningAppsPicker.addItem(withTitle: "\(app.localizedName ?? "应用") · \(app.bundleIdentifier!)") }
        runningAppsPicker.selectItem(at: 0)
    }

    @objc private func addRunningApp(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem - 1
        guard runningAppBundleIDs.indices.contains(index) else { return }
        let bundleID = runningAppBundleIDs[index]
        var values = normalizedBundleIDs(exceptionsEditor.string)
        if !values.contains(bundleID) { values.append(bundleID) }
        preferences.excludedBundleIDs = values
        exceptionsEditor.string = values.joined(separator: "\n")
        sender.selectItem(at: 0)
        onPreferencesChanged?()
    }

    @objc private func accessibilityClicked() {
        if AppPermissions.accessibility { AppPermissions.openPrivacy("Privacy_Accessibility") }
        else { AppPermissions.requestAccessibility() }
        refresh()
    }
    @objc private func screenRecordingClicked() {
        if AppPermissions.screenRecording { AppPermissions.openPrivacy("Privacy_ScreenCapture") }
        else { AppPermissions.requestScreenRecording() }
        refresh()
    }
    @objc private func importSettingsClicked() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = "导入跃窗设置"
        panel.message = "选择之前导出的 WindowHop JSON 设置文件。"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                try self.preferences.importData(data)
                self.refresh()
                self.onPreferencesChanged?()
            } catch { self.showSettingsError("无法导入设置", error: error) }
        }
    }

    @objc private func exportSettingsClicked() {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.title = "导出跃窗设置"
        panel.nameFieldStringValue = "WindowHop-settings.json"
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url else { return }
            do { try self.preferences.exportData().write(to: url, options: .atomic) }
            catch { self.showSettingsError("无法导出设置", error: error) }
        }
    }

    private func showSettingsError(_ title: String, error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        if let window { alert.beginSheetModal(for: window) }
        else { alert.runModal() }
    }

    @objc private func previewClicked() { onPreview?() }
    @objc private func openWindowsClicked() { onOpenWindows?() }
    @objc private func reconnectKeyboardClicked() { onReconnectKeyboard?() }

    private func bind(_ control: NSControl, refresh: @escaping () -> Void, change: @escaping () -> Void) {
        bindingSequence += 1
        let id = "setting-\(bindingSequence)"
        control.identifier = NSUserInterfaceItemIdentifier(id)
        control.target = self
        control.action = #selector(controlChanged(_:))
        actions[id] = change
        refreshers.append(refresh)
        refresh()
    }

    private func checkbox(_ title: String, get: @escaping () -> Bool, set: @escaping (Bool) -> Void) -> NSView {
        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.setAccessibilityLabel(title)
        bind(toggle, refresh: { toggle.state = get() ? .on : .off }, change: { set(toggle.state == .on) })
        return labeledRow(title, control: toggle)
    }

    private func pickerRow(_ title: String, labels: [String], values: [String],
                           get: @escaping () -> String, set: @escaping (String) -> Void) -> NSView {
        let picker = NSPopUpButton(frame: .zero, pullsDown: false)
        picker.addItems(withTitles: labels)
        picker.setAccessibilityLabel(title)
        picker.widthAnchor.constraint(greaterThanOrEqualToConstant: 168).isActive = true
        bind(picker, refresh: { picker.selectItem(at: values.firstIndex(of: get()) ?? 0) }, change: {
            let index = picker.indexOfSelectedItem
            if values.indices.contains(index) { set(values[index]) }
        })
        return labeledRow(title, control: picker)
    }

    private func segmentedRow(_ title: String, labels: [String], values: [String],
                              get: @escaping () -> String, set: @escaping (String) -> Void) -> NSView {
        let segmented = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: nil, action: nil)
        segmented.segmentStyle = .rounded
        segmented.setAccessibilityLabel(title)
        let segmentWidth: CGFloat = labels.count >= 4 ? 66 : 74
        for i in labels.indices { segmented.setWidth(segmentWidth, forSegment: i) }
        bind(segmented, refresh: { segmented.selectedSegment = values.firstIndex(of: get()) ?? 0 }, change: {
            let index = segmented.selectedSegment
            if values.indices.contains(index) { set(values[index]) }
        })
        return labeledRow(title, control: segmented)
    }

    private func labeledRow(_ title: String, control: NSView) -> NSStackView {
        let row = horizontal(spacing: 14)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(label)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        row.addArrangedSubview(control)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true
        return row
    }

    private func permissionRow(title: String, detail: String, status: NSTextField, button: NSButton) -> NSStackView {
        let row = horizontal(spacing: 14)
        let labels = vertical(spacing: 5)
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .medium)
        labels.addArrangedSubview(heading)
        addFullWidth(text(detail, size: 11), to: labels)
        status.font = .systemFont(ofSize: 11, weight: .medium)
        labels.addArrangedSubview(status)
        labels.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(labels)
        row.addArrangedSubview(button)
        button.bezelStyle = .rounded
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return row
    }

    private func shortcutLegend(_ firstKey: String, _ firstTitle: String, _ secondKey: String, _ secondTitle: String) -> NSStackView {
        let row = horizontal(spacing: 9)
        for (key, title) in [(firstKey, firstTitle), (secondKey, secondTitle)] {
            let keyLabel = NSTextField(labelWithString: key)
            keyLabel.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
            keyLabel.textColor = .secondaryLabelColor
            keyLabel.alignment = .center
            keyLabel.wantsLayer = true
            keyLabel.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.2).cgColor
            keyLabel.layer?.cornerRadius = 6
            keyLabel.layer?.borderWidth = 0.7
            keyLabel.layer?.borderColor = NSColor.separatorColor.cgColor
            keyLabel.widthAnchor.constraint(equalToConstant: 26).isActive = true
            keyLabel.heightAnchor.constraint(equalToConstant: 22).isActive = true
            row.addArrangedSubview(keyLabel)
            let label = text(title, size: 11)
            label.widthAnchor.constraint(equalToConstant: 174).isActive = true
            row.addArrangedSubview(label)
        }
        return row
    }

    private func group(title: String) -> SettingsCardGroupView {
        SettingsCardGroupView(title: title)
    }
    private func addFullWidth(_ view: NSView, to group: SettingsCardGroupView) {
        group.addRow(view)
    }
    private func text(_ string: String, size: CGFloat) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: string)
        field.font = .systemFont(ofSize: size)
        field.textColor = .secondaryLabelColor
        field.maximumNumberOfLines = 0
        field.lineBreakMode = .byWordWrapping
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    private func vertical(spacing: CGFloat) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.detachesHiddenViews = true
        return stack
    }
    private func horizontal(spacing: CGFloat) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        return stack
    }
    private func addFullWidth(_ view: NSView, to stack: NSStackView) {
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    private func separator() -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        return line
    }
}

/// NSTextView starts with an explicit hit-test area and always covers its clip
/// view, including while the editor is empty. The document can grow vertically
/// without horizontal scrolling or changes to the current first responder.
private final class SettingsTextEditorScrollView: NSScrollView {
    private var synchronizingEditor = false

    override func layout() {
        super.layout()
        synchronizeEditorViewport()
    }

    override func tile() {
        super.tile()
        synchronizeEditorViewport()
    }

    func synchronizeEditorViewport() {
        guard !synchronizingEditor, let editor = documentView as? NSTextView else { return }
        let viewport = contentView.bounds.size
        guard viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0 else { return }
        synchronizingEditor = true
        defer { synchronizingEditor = false }
        editor.minSize = NSSize(width: 0, height: viewport.height)
        let width = viewport.width
        let containerWidth = max(1, width - editor.textContainerInset.width * 2)
        if let container = editor.textContainer, abs(container.containerSize.width - containerWidth) > 0.5 {
            container.containerSize = NSSize(width: containerWidth, height: CGFloat.greatestFiniteMagnitude)
        }
        var textHeight = editor.textContainerInset.height * 2
        if let manager = editor.layoutManager, let container = editor.textContainer {
            manager.ensureLayout(for: container)
            textHeight += manager.usedRect(for: container).height
        }
        let height = max(viewport.height, ceil(textHeight))
        if abs(editor.frame.width - width) > 0.5 || abs(editor.frame.height - height) > 0.5 {
            editor.setFrameSize(NSSize(width: width, height: height))
        }
    }
}

private final class SettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
}

private final class SettingsSidebarButton: NSButton {
    var isSelected = false { didSet { needsDisplay = true } }
    private let sidebarTitle: String
    private let sidebarSymbol: String
    init(title: String, symbol: String) {
        sidebarTitle = title
        sidebarSymbol = symbol
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        setButtonType(.momentaryPushIn)
        focusRingType = .none
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isSelected || isHighlighted {
            let pillRect = bounds.insetBy(dx: 0, dy: 2)
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 9, yRadius: 9)
            let fillColor = isSelected
                ? (isDark ? NSColor.white.withAlphaComponent(0.13) : NSColor.white.withAlphaComponent(0.75))
                : NSColor.quaternaryLabelColor.withAlphaComponent(0.22)
            fillColor.setFill()
            pillPath.fill()
            if isSelected {
                (isDark ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.10)).setStroke()
                pillPath.lineWidth = 0.8
                pillPath.stroke()
            }
        }
        let color = isSelected ? NSColor.labelColor : NSColor.secondaryLabelColor
        let symbol = NSImage(systemSymbolName: sidebarSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: isSelected ? .medium : .regular))?
            .withSymbolConfiguration(.init(paletteColors: [color]))
        let symbolRect = NSRect(x: 12, y: (bounds.height - 17) / 2, width: 17, height: 17)
        if let symbol {
            symbol.draw(in: symbolRect)
        }
        (sidebarTitle as NSString).draw(at: NSPoint(x: 38, y: (bounds.height - 17) / 2), withAttributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: isSelected ? .semibold : .regular), .foregroundColor: color
        ])
    }
}

/// Interactive three-card visual style picker matching the Liquid Glass redesign.
private final class SettingsStyleCardsView: NSView {
    private let preferences: AppPreferences
    private let onSelect: (String) -> Void
    private var pressedIndex: Int?
    private let styles: [(id: String, title: String)] = [
        ("thumbnails", "缩略图"),
        ("icons", "应用图标"),
        ("titles", "窗口标题")
    ]

    init(preferences: AppPreferences, onSelect: @escaping (String) -> Void) {
        self.preferences = preferences
        self.onSelect = onSelect
        super.init(frame: .zero)
        setAccessibilityLabel("显示样式选择卡片")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func cardRect(at index: Int) -> NSRect {
        let gap: CGFloat = 12
        let width = floor((bounds.width - gap * 2) / 3)
        return NSRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: bounds.height)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = (0..<styles.count).first(where: { cardRect(at: $0).contains(point) }) else {
            super.mouseDown(with: event); return
        }
        pressedIndex = hit
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let active = pressedIndex else { return }
        let point = convert(event.locationInWindow, from: nil)
        let inside = cardRect(at: active).contains(point)
        if !inside {
            pressedIndex = nil
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let active = pressedIndex
        pressedIndex = nil
        needsDisplay = true
        if let active, cardRect(at: active).contains(point) {
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                wantsLayer = true
                let pulse = CATransition()
                pulse.type = .fade
                pulse.duration = 0.16
                pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer?.add(pulse, forKey: "styleCardSelect")
            }
            onSelect(styles[active].id)
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = preferences.appearanceTheme == "dark" ||
            (preferences.appearanceTheme == "system" && effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (index, item) in styles.enumerated() {
            let baseRect = cardRect(at: index)
            let rect = (!reduceMotion && pressedIndex == index) ? baseRect.insetBy(dx: 2.5, dy: 2.0) : baseRect
            let selected = preferences.appearanceStyle == item.id
            let cardPath = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: 12, yRadius: 12)
            (isDark ? NSColor(calibratedWhite: selected ? 0.19 : 0.14, alpha: 1)
                    : NSColor(calibratedWhite: selected ? 0.98 : 0.93, alpha: 1)).setFill()
            cardPath.fill()

            let borderColor = selected
                ? (isDark ? NSColor.white.withAlphaComponent(0.75) : NSColor.controlAccentColor)
                : (isDark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.10))
            borderColor.setStroke()
            cardPath.lineWidth = selected ? 1.5 : 0.8
            cardPath.stroke()

            // Miniature glass preview box inside card
            let previewRect = NSRect(x: rect.minX + 12, y: rect.minY + 32, width: rect.width - 24, height: rect.height - 46)
            let previewPath = NSBezierPath(roundedRect: previewRect, xRadius: 8, yRadius: 8)
            (isDark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.05)).setFill()
            previewPath.fill()
            (isDark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.07)).setStroke()
            previewPath.lineWidth = 0.6
            previewPath.stroke()

            if item.id == "thumbnails" {
                let cols = 3
                let gap: CGFloat = 5
                let cellW = (previewRect.width - 14 - gap * 2) / CGFloat(cols)
                let cellH = previewRect.height - 20
                for c in 0..<cols {
                    let cell = NSRect(x: previewRect.minX + 7 + CGFloat(c) * (cellW + gap), y: previewRect.minY + 10, width: cellW, height: cellH)
                    let cellPath = NSBezierPath(roundedRect: cell, xRadius: 4, yRadius: 4)
                    (c == 1 ? NSColor.white.withAlphaComponent(isDark ? 0.22 : 0.90)
                            : NSColor.white.withAlphaComponent(isDark ? 0.08 : 0.50)).setFill()
                    cellPath.fill()
                    if c == 1 {
                        (isDark ? NSColor.white.withAlphaComponent(0.45) : NSColor.controlAccentColor.withAlphaComponent(0.55)).setStroke()
                        cellPath.lineWidth = 0.9
                        cellPath.stroke()
                    }
                }
            } else if item.id == "icons" {
                let count = 4
                let size: CGFloat = min(22, (previewRect.width - 24) / CGFloat(count) - 4)
                let totalW = CGFloat(count) * size + CGFloat(count - 1) * 6
                let startX = previewRect.midX - totalW / 2
                let colors: [NSColor] = [.systemYellow, .systemBlue, .systemCyan, .systemPink]
                for i in 0..<count {
                    let iconRect = NSRect(x: startX + CGFloat(i) * (size + 6), y: previewRect.midY - size / 2, width: size, height: size)
                    if i == 1 {
                        let glow = NSBezierPath(roundedRect: iconRect.insetBy(dx: -3, dy: -3), xRadius: 7, yRadius: 7)
                        NSColor.white.withAlphaComponent(isDark ? 0.22 : 0.85).setFill()
                        glow.fill()
                    }
                    colors[i].withAlphaComponent(0.85).setFill()
                    NSBezierPath(roundedRect: iconRect, xRadius: 5, yRadius: 5).fill()
                }
            } else {
                for r in 0..<3 {
                    let rowH: CGFloat = 14
                    let rowRect = NSRect(x: previewRect.minX + 8, y: previewRect.maxY - 12 - CGFloat(r + 1) * rowH - CGFloat(r) * 4, width: previewRect.width - 16, height: rowH)
                    let rowPath = NSBezierPath(roundedRect: rowRect, xRadius: 4, yRadius: 4)
                    (r == 0 ? NSColor.white.withAlphaComponent(isDark ? 0.20 : 0.85)
                            : NSColor.white.withAlphaComponent(isDark ? 0.06 : 0.35)).setFill()
                    rowPath.fill()
                }
            }

            // Selected checkmark badge
            if selected {
                let badge = NSRect(x: rect.maxX - 24, y: rect.maxY - 24, width: 16, height: 16)
                NSColor.controlAccentColor.setFill()
                NSBezierPath(ovalIn: badge).fill()
                if let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 9, weight: .bold))?
                    .withSymbolConfiguration(.init(paletteColors: [.white])) {
                    check.draw(in: badge.insetBy(dx: 3.5, dy: 3.5))
                }
            }

            // Label at bottom
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: selected ? .semibold : .medium),
                .foregroundColor: selected ? (isDark ? NSColor.white : NSColor.labelColor) : NSColor.secondaryLabelColor
            ]
            let titleSize = (item.title as NSString).size(withAttributes: titleAttrs)
            (item.title as NSString).draw(at: NSPoint(x: rect.midX - titleSize.width / 2, y: rect.minY + 9), withAttributes: titleAttrs)
        }
    }
}

/// Modern macOS grouped settings section: subtle header + rounded Liquid Glass card with inset row hairlines.
private final class SettingsCardGroupView: NSView {
    private let card = SettingsCardBox()
    private let rowsStack = NSStackView()
    private var rowCount = 0

    init(title: String) {
        super.init(frame: .zero)
        let header = NSTextField(labelWithString: title)
        header.font = .systemFont(ofSize: 12, weight: .semibold)
        header.textColor = .secondaryLabelColor
        header.translatesAutoresizingMaskIntoConstraints = false

        card.translatesAutoresizingMaskIntoConstraints = false
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 0
        rowsStack.detachesHiddenViews = true
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(rowsStack)

        addSubview(header)
        addSubview(card)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.topAnchor.constraint(equalTo: topAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
            rowsStack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            rowsStack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            rowsStack.topAnchor.constraint(equalTo: card.topAnchor),
            rowsStack.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func addRow(_ view: NSView) {
        if let box = view as? NSBox, box.boxType == .separator { return }
        if rowCount > 0 {
            let dividerContainer = NSView()
            dividerContainer.translatesAutoresizingMaskIntoConstraints = false
            let line = SettingsHairlineView()
            line.translatesAutoresizingMaskIntoConstraints = false
            dividerContainer.addSubview(line)
            NSLayoutConstraint.activate([
                line.leadingAnchor.constraint(equalTo: dividerContainer.leadingAnchor, constant: 14),
                line.trailingAnchor.constraint(equalTo: dividerContainer.trailingAnchor, constant: -14),
                line.topAnchor.constraint(equalTo: dividerContainer.topAnchor),
                line.bottomAnchor.constraint(equalTo: dividerContainer.bottomAnchor),
                line.heightAnchor.constraint(equalToConstant: 0.5)
            ])
            rowsStack.addArrangedSubview(dividerContainer)
            dividerContainer.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        }
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 14),
            view.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -14),
            view.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 9),
            view.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -9)
        ])
        rowsStack.addArrangedSubview(wrapper)
        wrapper.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        rowCount += 1
    }
}

private final class SettingsCardBox: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
        (isDark ? NSColor.white.withAlphaComponent(0.055) : NSColor.black.withAlphaComponent(0.032)).setFill()
        path.fill()
        (isDark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.08)).setStroke()
        path.lineWidth = 0.7
        path.stroke()
    }
}

private final class SettingsHairlineView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        (isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.07)).setFill()
        bounds.fill()
    }
}
