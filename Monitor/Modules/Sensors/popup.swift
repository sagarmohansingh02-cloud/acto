//
//  popup.swift
//  Sensors
//
//  The Sensors panel of Acto. Based on Stats by Serhiy Mytrovtsiy, MIT License.
//

import Cocoa
import Kit
import SwiftUI

// MARK: - Model

/// One choice for the whole Mac, as in the panel. The helper stores it per fan.
internal enum FanPick: String, CaseIterable {
    case auto = "Automatic"
    case manual = "Manual"
    case frost = "Full Frost"
}

internal struct Reading: Identifiable {
    let id: String
    let name: String
    let value: String
    let history: [Double]
}

internal struct ReadingGroup: Identifiable {
    let id: String
    let icon: String
    let summary: String
    let rows: [Reading]
}

internal final class SensorsModel: ObservableObject {
    @Published var fans: [Fan] = []
    @Published var hottest: String = "–"
    @Published var hottestHistory: [Double] = []
    @Published var groups: [ReadingGroup] = []
    @Published var pick: FanPick = .auto
    @Published var speeds: [Int: Double] = [:]
    @Published var helperReady: Bool = true
    @Published var installing: Bool = false
    
    @Published var opened: Set<String> = [] // groups and rows the user unfolded
    
    var allFans: [Fan] = [] // hidden fans follow the mode too
    var refresh: () -> Void = {}
    
    private var pending: DispatchWorkItem?
    
    var linked: Bool {
        get { Store.shared.bool(key: "Sensors_fansSync", defaultValue: false) }
        set {
            Store.shared.set(key: "Sensors_fansSync", value: newValue)
            self.objectWillChange.send()
            guard newValue, let first = self.fans.first, let speed = self.speeds[first.id] else { return }
            self.slide(first.id, to: speed)
        }
    }
    
    func readChoices() {
        self.helperReady = SMCHelper.shared.isInstalled
        guard self.pending == nil else { return } // a change is on its way
        let choices = self.fans.map { SMCHelper.shared.choice($0.id) }
        if !choices.isEmpty, choices.allSatisfy({ $0 == .frost }) {
            self.pick = .frost
        } else if choices.contains(where: { $0 != .auto }) {
            self.pick = .manual
        } else {
            self.pick = .auto
        }
        for (fan, choice) in zip(self.fans, choices) {
            if case .speed(let rpm) = choice {
                self.speeds[fan.id] = min(fan.maxSpeed, max(fan.minSpeed, Double(rpm)))
            } else if self.speeds[fan.id] == nil {
                self.speeds[fan.id] = min(fan.maxSpeed, max(fan.minSpeed, Double(fan.customSpeed ?? Int(fan.minSpeed))))
            }
        }
    }
    
    func choose(_ new: FanPick) {
        self.pick = new
        self.send()
    }
    
    func slide(_ id: Int, to rpm: Double) {
        for fan in self.fans where fan.id == id || self.linked {
            self.speeds[fan.id] = min(fan.maxSpeed, max(fan.minSpeed, rpm))
        }
        // Wait for the slider to settle before the fans follow.
        self.pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.send() }
        self.pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
    
    private func send() {
        self.pending?.cancel()
        self.pending = nil
        for i in self.allFans.indices {
            let fan = self.allFans[i]
            let speed = self.speeds[fan.id] ?? self.fans.first.flatMap { self.speeds[$0.id] } ?? fan.minSpeed
            let rpm = Int(min(fan.maxSpeed, max(fan.minSpeed, speed)).rounded())
            switch self.pick {
            case .auto: SMCHelper.shared.set(fan.id, .auto)
            case .frost: SMCHelper.shared.set(fan.id, .frost)
            case .manual:
                self.allFans[i].customSpeed = rpm
                SMCHelper.shared.set(fan.id, .speed(rpm))
            }
        }
    }
    
    func install() {
        self.installing = true
        SMCHelper.shared.install { [weak self] _ in
            self?.installing = false
            self?.readChoices()
            NotificationCenter.default.post(name: .fanHelperState, object: nil, userInfo: ["state": SMCHelper.shared.isInstalled])
        }
    }
}

// MARK: - Views

/// A quiet line without axes: the shape matters here, the numbers are next to it.
private struct Sparkline: View {
    let values: [Double]
    var color: Color = .accentColor
    
    var body: some View {
        GeometryReader { geo in
            let low = self.values.min() ?? 0, high = self.values.max() ?? 1
            // At least 10 points of range, so that a steady reading looks steady.
            let middle = (low + high) / 2, half = max((high - low) / 2, 0.05)
            let points = self.values.enumerated().map { i, v in
                CGPoint(
                    x: geo.size.width * CGFloat(i) / CGFloat(max(self.values.count - 1, 1)),
                    y: geo.size.height * (1 - CGFloat((v - (middle - half)) / (2 * half)))
                )
            }
            if points.count > 1 {
                Path { p in
                    p.addLines(points)
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                    p.addLine(to: CGPoint(x: 0, y: geo.size.height))
                }
                .fill(LinearGradient(colors: [self.color.opacity(0.22), self.color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { $0.addLines(points) }
                    .stroke(self.color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { self.content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.055)))
    }
}

private struct FanCard: View {
    @ObservedObject var model: SensorsModel
    
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(self.model.fans, id: \.id) { fan in
                    self.row(fan)
                }
                if self.model.helperReady {
                    Picker("Fan mode", selection: Binding(get: { self.model.pick }, set: { self.model.choose($0) })) {
                        ForEach(FanPick.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if self.model.pick == .manual && self.model.fans.count > 1 {
                        Toggle("Move Both Together", isOn: Binding(get: { self.model.linked }, set: { self.model.linked = $0 }))
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))
                    }
                    Text(self.note)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("To control the fans, Acto needs a small background helper. macOS will ask for your password once.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(self.model.installing ? "Waiting for Approval…" : "Set Up Fan Control") { self.model.install() }
                        .disabled(self.model.installing)
                }
            }
            .padding(12)
        }
    }
    
    private func row(_ fan: Fan) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(fan.name).font(.system(size: 13))
                Spacer()
                Text(Int(fan.value).formatted()).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Text("RPM").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if self.model.helperReady && self.model.pick == .manual {
                Slider(
                    value: Binding(get: { self.model.speeds[fan.id] ?? fan.minSpeed }, set: { self.model.slide(fan.id, to: $0) }),
                    in: fan.minSpeed...max(fan.maxSpeed, fan.minSpeed + 1)
                )
                .controlSize(.small)
                .accessibilityLabel("\(fan.name) fan speed")
                .accessibilityValue("\(Int(self.model.speeds[fan.id] ?? fan.minSpeed)) RPM")
            } else {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(Color.accentColor)
                            .frame(width: max(4, geo.size.width * min(1, max(0, fan.value / max(fan.maxSpeed, 1)))))
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
        }
    }
    
    private var note: String {
        switch self.model.pick {
        case .auto: return "Never stops. Speeds up with heat."
        case .manual: return "Holds your speed. Goes to full speed above 98°C until your Mac cools."
        case .frost: return "Both fans at maximum speed."
        }
    }
}

private struct FoldRow<Label: View>: View {
    let isOpen: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovered = false
    
    var body: some View {
        Button(action: self.action) {
            self.label
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color.primary.opacity(self.hovered ? 0.05 : 0))
        .onHover { self.hovered = $0 }
        .accessibilityValue(self.isOpen ? "Expanded" : "Collapsed")
    }
}

private struct GroupsCard: View {
    @ObservedObject var model: SensorsModel
    
    var body: some View {
        Card {
            ForEach(Array(self.model.groups.enumerated()), id: \.element.id) { i, group in
                if i > 0 { Divider().padding(.leading, 40) }
                let isOpen = self.model.opened.contains(group.id)
                FoldRow(isOpen: isOpen, action: { self.toggle(group.id) }, label: {
                    HStack(spacing: 8) {
                        Image(systemName: group.icon).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20)
                        Text(localizedString(group.id)).font(.system(size: 13))
                        Spacer()
                        Text(group.summary).font(.system(size: 13, weight: .medium)).monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                    .frame(height: 36)
                })
                if isOpen {
                    ForEach(group.rows) { self.reading($0) }
                    Color.clear.frame(height: 6)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    
    @ViewBuilder private func reading(_ row: Reading) -> some View {
        let isOpen = self.model.opened.contains(row.id)
        FoldRow(isOpen: isOpen, action: { self.toggle(row.id) }, label: {
            HStack {
                Text(row.name).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(row.value).monospacedDigit()
            }
            .font(.system(size: 12))
            .padding(.leading, 28)
            .frame(height: 24)
        })
        if isOpen {
            Sparkline(values: row.history).frame(height: 36).padding(.leading, 40).padding(.trailing, 12).padding(.bottom, 6)
        }
    }
    
    private func toggle(_ id: String) {
        if self.model.opened.contains(id) { self.model.opened.remove(id) } else { self.model.opened.insert(id) }
        self.model.refresh()
    }
}

internal struct SensorsPanel: View {
    @ObservedObject var model: SensorsModel
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(self.model.hottest).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text("Hottest Core").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .fixedSize()
                Sparkline(values: self.model.hottestHistory).frame(height: 44)
            }
            .padding(.horizontal, 4)
            if !self.model.fans.isEmpty { FanCard(model: self.model) }
            if !self.model.groups.isEmpty { GroupsCard(model: self.model) }
        }
        .frame(width: Constants.Popup.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Popup

internal class Popup: PopupWrapper {
    private let model = SensorsModel()
    private var host: NSHostingView<SensorsPanel>?
    private var observers: [NSObjectProtocol] = []
    
    private var histories: [String: LineChartData] = [:]
    private var sensors: [Sensor_p] = []
    private let settingsView: NSStackView = NSStackView()
    private var settingsLoaded: Bool = false
    
    private var unknownSensorsState: Bool { Store.shared.bool(key: "Sensors_unknown", defaultValue: false) }
    
    public init() {
        super.init(ModuleType.sensors, frame: NSRect(x: 0, y: 0, width: Constants.Popup.width, height: 0))
        
        self.orientation = .vertical
        self.spacing = 0
        self.translatesAutoresizingMaskIntoConstraints = false
        self.widthAnchor.constraint(equalToConstant: Constants.Popup.width).isActive = true
        
        self.settingsView.orientation = .vertical
        self.settingsView.spacing = Constants.Settings.margin
        self.settingsView.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Keyboard shortcut"), component: KeyboardShartcutView(
                callback: self.setKeyboardShortcut,
                value: self.keyboardShortcut
            ))
        ]))
        
        self.model.refresh = { [weak self] in self?.render() }
        self.observers.append(NotificationCenter.default.addObserver(forName: .fanHelperState, object: nil, queue: .main) { [weak self] _ in
            self?.model.readChoices()
        })
    }
    
    deinit {
        self.observers.forEach { NotificationCenter.default.removeObserver($0) }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func loadContent() {
        self.render()
        let host = NSHostingView(rootView: SensorsPanel(model: self.model))
        host.translatesAutoresizingMaskIntoConstraints = false
        host.postsFrameChangedNotifications = true
        self.addArrangedSubview(host)
        self.host = host
        // Unfolding a group or switching to Manual changes the height.
        self.observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: host, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.resizeToFitContent() }
        })
        self.resizeToFitContent()
    }
    
    public override func unloadContent() {
        if self.observers.count > 1, let observer = self.observers.popLast() {
            NotificationCenter.default.removeObserver(observer)
        }
        self.host = nil
    }
    
    internal func setup(_ values: [Sensor_p]? = nil, reload: Bool = false) {
        if !reload {
            guard let values else { return }
            self.sensors = values
            let keys = Set(values.map { $0.key })
            self.histories = self.histories.filter { keys.contains($0.key) }
            if self.settingsLoaded { self.loadSettings() }
        }
        if self.contentLoaded { self.render() }
    }
    
    internal func usageCallback(_ values: [Sensor_p]) {
        let date = Date()
        DispatchQueue.main.async {
            values.filter { $0 is Sensor }.forEach { s in
                let history = self.histories[s.key] ?? LineChartData(capacity: 120)
                self.histories[s.key] = history
                history.append(DoubleValue(s.localValue/100, at: date))
            }
            self.sensors = values
            guard self.contentLoaded, self.window?.isVisible ?? false else { return }
            self.render()
        }
    }
    
    public override func appear() {
        self.render()
    }
    
    private func history(_ key: String) -> [Double] {
        self.histories[key]?.snapshot().compactMap { $0?.value } ?? []
    }
    
    private func render() {
        let visible = self.sensors.filter { $0.popupState && (self.unknownSensorsState || $0.group != .unknown) }
        
        self.model.allFans = self.sensors.compactMap { $0 as? Fan }.filter { !$0.isComputed }
        self.model.fans = visible.compactMap { $0 as? Fan }.filter { !$0.isComputed }
        self.model.readChoices()
        
        let temperatures = visible.filter { $0.type == .temperature }
        let hottest = self.sensors.filter { $0.type == .temperature && ($0.group == .CPU || $0.group == .GPU) }.max { $0.value < $1.value }
        self.model.hottest = hottest?.formattedPopupValue ?? "–"
        if let key = self.sensors.first(where: { $0.name == "Hottest CPU" })?.key ?? hottest?.key {
            self.model.hottestHistory = self.history(key)
        }
        
        var groups: [ReadingGroup] = []
        func add(_ name: String, _ icon: String, _ list: [Sensor_p], summary: Sensor_p?) {
            guard !list.isEmpty else { return }
            groups.append(ReadingGroup(id: name, icon: icon, summary: summary?.formattedPopupValue ?? "", rows: list.map {
                Reading(id: "\(name)/\($0.key)", name: $0.name, value: $0.formattedPopupValue, history: self.model.opened.contains("\(name)/\($0.key)") ? self.history($0.key) : [])
            }))
        }
        func warmest(_ list: [Sensor_p]) -> Sensor_p? { list.max { $0.value < $1.value } }
        
        let cpu = temperatures.filter { $0.group == .CPU }, gpu = temperatures.filter { $0.group == .GPU }
        let rest = temperatures.filter { $0.group != .CPU && $0.group != .GPU }
        add("CPU", "cpu", cpu, summary: cpu.first { $0.name == "Average CPU" } ?? warmest(cpu))
        add("GPU", "display", gpu, summary: gpu.first { $0.name == "Average GPU" } ?? warmest(gpu))
        add("Other", "thermometer.medium", rest, summary: warmest(rest))
        for (type, icon) in [(SensorType.power, "bolt"), (.energy, "leaf"), (.voltage, "powerplug"), (.current, "waveform.path")] {
            let list = visible.filter { $0.type == type }
            // Values of different parts do not add up to anything meaningful, so no headline here.
            add(type.rawValue, icon, list, summary: list.count == 1 ? list.first : nil)
        }
        self.model.groups = groups
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView? {
        if !self.settingsLoaded {
            self.loadSettings()
            self.settingsLoaded = true
        }
        return self.settingsView
    }
    
    private func loadSettings() {
        let id = NSUserInterfaceItemIdentifier("sensor")
        self.settingsView.subviews.filter { $0.identifier == id }.forEach { $0.removeFromSuperview() }
        
        let sensors = self.sensors.filter { self.unknownSensorsState || $0.group != .unknown }
        var types: [SensorType] = []
        sensors.forEach { if !types.contains($0.type) { types.append($0.type) } }
        
        types.forEach { type in
            let section = PreferencesSection(title: localizedString(type.rawValue))
            section.identifier = id
            sensors.filter { $0.type == type && !($0 is Fan && $0.isComputed) }.forEach { s in
                let btn = self.switchView(action: #selector(self.toggleSensor), state: s.popupState)
                btn.identifier = NSUserInterfaceItemIdentifier(rawValue: s.key)
                section.add(PreferencesRow(localizedString(s.name), component: btn))
            }
            self.settingsView.addArrangedSubview(section)
        }
    }
    
    @objc private func toggleSensor(_ sender: NSControl) {
        guard let id = sender.identifier else { return }
        Store.shared.set(key: "sensor_\(id.rawValue)_popup", value: controlState(sender))
        self.setup(reload: true)
    }
}

// MARK: - Dashboard row

internal class ValueSensorView: NSStackView {
    public var callback: (() -> Void)
    
    private var labelView: LabelField = {
        let view = LabelField(frame: NSRect.zero)
        view.cell?.truncatesLastVisibleLine = true
        return view
    }()
    private var valueView: ValueField = ValueField(frame: NSRect.zero)
    
    private let isToggleable: Bool
    
    public init(_ sensor: Sensor_p, width: CGFloat, toggleable: Bool = true, callback: @escaping (() -> Void)) {
        self.callback = callback
        self.isToggleable = toggleable
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 22))
        
        self.wantsLayer = true
        self.orientation = .horizontal
        self.distribution = .fillProportionally
        self.spacing = 0
        self.layer?.cornerRadius = 3
        
        self.labelView.stringValue = sensor.name
        self.labelView.toolTip = sensor.key
        self.valueView.stringValue = sensor.formattedValue
        
        self.addArrangedSubview(self.labelView)
        self.addArrangedSubview(self.valueView)
        
        if self.isToggleable {
            self.addTrackingArea(NSTrackingArea(
                rect: NSRect(x: 0, y: 0, width: self.frame.width, height: 22),
                options: [NSTrackingArea.Options.activeAlways, NSTrackingArea.Options.mouseEnteredAndExited, NSTrackingArea.Options.activeInActiveApp],
                owner: self,
                userInfo: nil
            ))
        }
        
        NSLayoutConstraint.activate([
            self.labelView.heightAnchor.constraint(equalToConstant: 16),
            self.heightAnchor.constraint(equalToConstant: self.bounds.height)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public func update(_ value: String) {
        self.valueView.stringValue = value
    }
    
    override func mouseDown(with theEvent: NSEvent) {
        guard self.isToggleable else { return }
        self.callback()
    }
    
    public override func mouseEntered(with: NSEvent) {
        guard self.isToggleable else { return }
        self.layer?.backgroundColor = .init(gray: 0.01, alpha: 0.05)
    }
    
    public override func mouseExited(with: NSEvent) {
        guard self.isToggleable else { return }
        self.layer?.backgroundColor = .none
    }
}
