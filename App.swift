import AVFoundation
import SwiftUI

let support = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
let channelFile = support.appending(path: "EKRadio/channels.json")
// 맥에서 유로트럭 2가 쓰는 폴더. 이 안에서 라디오와 관련된 것:
//   live_streams.sii  인터넷 라디오 목록 (이 앱이 채널을 넣고 빼는 파일)
//   music/            게임 라디오로 들을 내 음악 파일을 넣는 곳
let defaultGameFolder = support.appending(path: "Euro Truck Simulator 2")
let defaultChannelFile = Bundle.main.url(forResource: "channels", withExtension: "json")!

let ownRegion = "직접 추가"

extension Channel {
    var group: String { region ?? ownRegion }
}

final class Radio: ObservableObject {
    @Published var channels: [Channel] {
        didSet {
            if let id = listening, !channels.contains(where: { $0.id == id }) { stopListening() }
            save()
        }
    }
    @Published var installed = false
    @Published var running = false
    @Published var radioNote = radioHint
    @Published var gameNote = "유로트럭 라디오 목록에 아래에서 켠 채널을 넣습니다."
    @Published var customGameFolder = UserDefaults.standard.string(forKey: "gameFolder")
    @Published var listening: String?  // 앱에서 듣고 있는 채널의 id
    @Published var openRegions: Set<String>  // 화면에 펼쳐 둔 지역
    @Published var listenError: String?
    @Published var log: [String] = []
    @Published var update: Update?  // 설치할 수 있는 새 버전
    @Published var updateNote = ""
    @Published var updating = false  // 확인하거나 받는 중
    let version = Bundle.main.infoDictionary!["CFBundleShortVersionString"] as! String
    private static let radioHint = "게임하는 동안 켜 두세요. 이 창을 닫으면 함께 꺼집니다."
    private let player = AVPlayer()
    private var playerWatch: [NSKeyValueObservation] = []
    private lazy var relay = Relay(
        ffmpeg: Bundle.main.url(forAuxiliaryExecutable: "ffmpeg")!,
        channel: { id in DispatchQueue.main.sync { self.channels.first { $0.id == id } } },
        note: { text in DispatchQueue.main.async { if self.running { self.radioNote = text }; self.write(text) } },
        detail: { text in DispatchQueue.main.async { self.write(text) } })

    init() {
        let defaults = Self.load(defaultChannelFile)!
        let channels = Self.load(channelFile).map { addRegions($0, defaults) } ?? defaults
        self.channels = channels
        openRegions = Set(channels.filter(\.on).map(\.group))
        refreshInstalled()
        checkUpdate()
    }

    private static func load(_ url: URL) -> [Channel]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Channel].self, from: $0) }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: channelFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(channels).write(to: channelFile, options: .atomic)
        } catch {
            gameNote = "채널을 저장하지 못했습니다: \(error.localizedDescription)"
            return
        }
        if installed { updateGame(install: true, done: "변경한 채널을 게임에 반영했습니다.") }
    }

    func write(_ text: String) {
        let time = Date.now.formatted(date: .omitted, time: .standard)
        log += text.split(separator: "\n").map { "\(time)  \($0)" }
        log = log.suffix(1000)
    }

    var gameFolder: URL { customGameFolder.map { URL(filePath: $0) } ?? defaultGameFolder }
    var gameList: URL { gameFolder.appending(path: "live_streams.sii") }
    var gameFound: Bool { FileManager.default.fileExists(atPath: gameList.path) }

    /// nil이면 자동 감지로 되돌린다.
    func setGameFolder(_ url: URL?) {
        customGameFolder = url?.path
        UserDefaults.standard.set(url?.path, forKey: "gameFolder")
        refreshInstalled()
        write("유로트럭 폴더: \(gameFolder.path)" + (gameFound ? "" : " (라디오 목록 없음)"))
    }

    func resetChannels() { channels = Self.load(defaultChannelFile)! }

    /// 지역 이름. 목록에 나온 순서대로, 직접 추가한 채널은 맨 뒤.
    var regions: [String] {
        let names = channels.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return names.filter { $0 != ownRegion } + names.filter { $0 == ownRegion }
    }

    func turn(_ channel: Channel, on: Bool) {
        if let i = channels.firstIndex(where: { $0.id == channel.id }) { channels[i].on = on }
    }

    func refreshInstalled() {
        installed = (try? String(contentsOf: gameList, encoding: .utf8))?.contains("\"\(relayAddress)") ?? false
    }

    func checkUpdate() {
        inBackground("새 버전을 확인하는 중…", failed: "새 버전을 확인하지 못했습니다.") { try findUpdate(current: self.version) } then: { update in
            self.update = update
            self.updateNote = update == nil ? "최신 버전입니다." : "업데이트를 누르면 설치 파일을 받아 열고 EKRadio를 끕니다."
        }
    }

    func install(_ update: Update) {
        inBackground("새 버전 \(update.version) 받는 중…", failed: "업데이트하지 못했습니다.") { try download(update) } then: { file in
            NSWorkspace.shared.open(file, configuration: .init()) { _, error in
                DispatchQueue.main.async {
                    if let error { self.updateNote = "설치 파일을 열지 못했습니다. \(error.localizedDescription)" } else { NSApp.terminate(nil) }
                }
            }
        }
    }

    private func inBackground<T>(_ note: String, failed: String, _ work: @escaping () throws -> T, then: @escaping (T) -> Void) {
        updating = true
        updateNote = note
        DispatchQueue.global().async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                self.updating = false
                do { then(try result.get()) } catch { self.updateNote = "\(failed) \(error.localizedDescription)" }
                self.write("버전 \(self.version): \(self.updateNote)")
            }
        }
    }

    func updateGame(install: Bool, done: String) {
        do {
            try EKRadio.updateGame(gameFolder, install ? channels.filter(\.on) : [])
            let gameOpen = NSWorkspace.shared.runningApplications.contains { $0.executableURL?.lastPathComponent == "eurotrucks2" }
            gameNote = done + (gameOpen ? " 게임을 다시 시작해야 보입니다." : "")
        } catch { gameNote = error.localizedDescription }
        refreshInstalled()
        write(gameNote)
    }

    func listen(_ channel: Channel) {
        stopListening()
        listening = channel.id
        DispatchQueue.global().async {
            let result = Result { try resolve(channel.source) }
            DispatchQueue.main.async {
                guard self.listening == channel.id else { return }  // 기다리는 사이 다른 채널을 고름
                let item: AVPlayerItem
                do { item = AVPlayerItem(url: try result.get()) } catch {
                    return self.failListening("\(channel.title): 방송 주소를 받지 못했습니다. \(error.localizedDescription)")
                }
                self.playerWatch = [
                    item.observe(\.status) { item, _ in
                        guard item.status == .failed else { return }
                        let reason = item.error?.localizedDescription ?? ""
                        DispatchQueue.main.async { self.failListening("\(channel.title): 재생하지 못했습니다. \(reason)") }
                    },
                    self.player.observe(\.timeControlStatus) { player, _ in
                        guard player.timeControlStatus == .playing else { return }
                        DispatchQueue.main.async { self.write("\(channel.title) 앱에서 듣는 중") }
                    },
                ]
                self.player.replaceCurrentItem(with: item)
                self.player.play()
            }
        }
    }

    func stopListening() {
        playerWatch = []
        player.replaceCurrentItem(with: nil)
        listening = nil
    }

    private func failListening(_ reason: String) {
        stopListening()
        listenError = reason
        write(reason)
    }

    func start() {
        do {
            try relay.start()
            running = true
            radioNote = "준비됐습니다. 게임 라디오에서 채널을 고르세요."
        } catch { radioNote = error.localizedDescription }
        write(radioNote)
    }

    func stop() {
        relay.stop()
        running = false
        radioNote = Self.radioHint
        write("라디오를 껐습니다.")
    }
}

struct ContentView: View {
    @EnvironmentObject private var radio: Radio
    @Environment(\.openWindow) private var openWindow
    @State private var choosingFolder = false
    @State private var editing: Channel?
    @State private var deleting: Channel?
    @State private var resetting = false
    @AppStorage("onlyOn") private var onlyOn = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button(radio.running ? "중지" : "시작") { radio.running ? radio.stop() : radio.start() }
                } label: {
                    Label(radio.running ? "라디오 켜짐" : "라디오 꺼짐", systemImage: radio.running ? "dot.radiowaves.left.and.right" : "pause.circle")
                    Text(radio.radioNote)
                }
                LabeledContent {
                    if radio.installed {
                        Button("삭제") { radio.updateGame(install: false, done: "게임에서 한국 라디오를 뺐습니다.") }
                    } else {
                        Button("설치") { radio.updateGame(install: true, done: "게임 라디오 목록에 넣었습니다.") }
                    }
                } label: {
                    Label(radio.installed ? "게임에 설치됨" : "게임에 설치 안 됨", systemImage: radio.installed ? "checkmark.circle" : "circle.dashed")
                    Text(radio.gameNote)
                }
                LabeledContent {
                    if radio.customGameFolder != nil { Button("자동 감지") { radio.setGameFolder(nil) } }
                    Button("변경…") { choosingFolder = true }
                } label: {
                    Label("유로트럭 폴더 (\(!radio.gameFound ? "라디오 목록 없음" : radio.customGameFolder == nil ? "자동 감지됨" : "직접 지정"))",
                          systemImage: radio.gameFound ? "folder" : "questionmark.folder")
                    Text((radio.gameFolder.path as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
                }
                LabeledContent {
                    Group {
                        if let update = radio.update {
                            Button("업데이트") { radio.install(update) }.buttonStyle(.borderedProminent)
                        } else {
                            Button("업데이트 확인") { radio.checkUpdate() }
                        }
                    }
                    .disabled(radio.updating)
                } label: {
                    Label("버전 \(radio.version)" + (radio.update.map { " → 새 버전 \($0.version)" } ?? ""), systemImage: radio.update == nil ? "info.circle" : "arrow.down.circle")
                    Text(radio.updateNote)
                }
            } footer: {
                Text("""
                    맥 기본 위치: ~/Library/Application Support/Euro Truck Simulator 2
                    live_streams.sii는 인터넷 라디오 목록, music 폴더는 게임에서 들을 내 음악 파일입니다.
                    """)
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Toggle("선택한 채널만 보기", isOn: $onlyOn).toggleStyle(.switch)
            } header: {
                HStack {
                    Text("채널 \(radio.channels.filter(\.on).count)개 켜짐")
                    Spacer()
                    Button("기본 채널로 되돌리기") { resetting = true }
                    Button("채널 추가") { editing = Channel() }
                }
            }
            ForEach(radio.regions, id: \.self) { region in
                let all = radio.channels.filter { $0.group == region }, on = all.filter(\.on)
                if !onlyOn {
                    Section {
                        let open = radio.openRegions.contains(region)
                        Button { radio.openRegions.formSymmetricDifference([region]) } label: {
                            HStack {
                                Image(systemName: "chevron.right").rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12)
                                RegionTitle(name: region, on: on.count, all: all.count)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(open ? "펼침" : "접힘")
                        if open { rows(all) }
                    }
                } else if !on.isEmpty {
                    Section { rows(on) } header: { RegionTitle(name: region, on: on.count, all: all.count) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 500, minHeight: 460)
        .toolbar {
            Button("GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/YUCHANOH/EKRadio")!) }.help("EKRadio GitHub 저장소 열기")
            Button("로그", systemImage: "list.bullet.rectangle") { openWindow(id: "log") }.help("로그 창 열기")
        }
        .onDisappear { NSApp.terminate(nil) }  // 로그 창이 남아 있어도 이 창을 닫으면 라디오까지 끈다
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { radio.setGameFolder(url) }
        }
        .fileDialogDefaultDirectory(radio.gameFolder)
        .fileDialogBrowserOptions(.includeHiddenFiles)  // 라이브러리 폴더는 숨겨져 있다
        .alert("방송을 들을 수 없습니다", isPresented: .init(get: { radio.listenError != nil }, set: { if !$0 { radio.listenError = nil } })) {} message: {
            Text(radio.listenError ?? "")
        }
        .sheet(item: $editing) { channel in
            Editor(channel: channel) { edited in
                if let i = radio.channels.firstIndex(where: { $0.id == edited.id }) {
                    radio.channels[i] = edited
                } else {
                    radio.channels.append(edited)
                    radio.openRegions.insert(edited.group)
                }
            }
        }
        .confirmationDialog("\(deleting?.name ?? "") 채널을 삭제할까요?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { channel in
            Button("삭제", role: .destructive) { radio.channels.removeAll { $0.id == channel.id } }
        }
        .confirmationDialog("기본 채널로 되돌릴까요?", isPresented: $resetting) {
            Button("되돌리기", role: .destructive) { radio.resetChannels() }
        } message: {
            Text("직접 추가하거나 고친 채널이 사라집니다.")
        }
    }

    private func rows(_ channels: [Channel]) -> some View {
        ForEach(channels) { channel in
            HStack {
                Toggle(channel.name, isOn: .init(get: { channel.on }, set: { radio.turn(channel, on: $0) })).labelsHidden().toggleStyle(.checkbox)
                Logo(name: channel.logo ?? channel.id)
                Text(channel.name).foregroundStyle(channel.on ? .primary : .secondary)
                Spacer()
                Text(channel.freq).monospacedDigit().foregroundStyle(.secondary)
                let on = radio.listening == channel.id
                Button(on ? "\(channel.name) 그만 듣기" : "\(channel.name) 듣기", systemImage: on ? "stop.fill" : "play.fill") {
                    on ? radio.stopListening() : radio.listen(channel)
                }
                .foregroundStyle(on ? Color.accentColor : .primary)
                Button("\(channel.name) 수정", systemImage: "pencil") { editing = channel }
                Button("\(channel.name) 삭제", systemImage: "trash") { deleting = channel }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
    }
}

struct RegionTitle: View {
    let name: String
    let on, all: Int

    var body: some View {
        HStack {
            Text(name).fontWeight(.semibold)
            Spacer()
            Text("\(all)개 중 \(on)개 켜짐").font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct Logo: View {
    let name: String

    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "logos"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFit().padding(.horizontal, 5).padding(.vertical, 4)
            } else {
                Image(systemName: "radio").foregroundStyle(.gray)
            }
        }
        .frame(width: 72, height: 28)
        .background(.white, in: .rect(cornerRadius: 6))  // 남색 로고가 많아 다크 모드에서도 흰 바탕을 쓴다
        .accessibilityHidden(true)
    }
}

struct LogView: View {
    @EnvironmentObject private var radio: Radio

    var body: some View {
        ScrollView {
            Text(radio.log.isEmpty ? "아직 기록이 없습니다." : radio.log.joined(separator: "\n"))
                .font(.callout.monospaced()).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .defaultScrollAnchor(.bottom)
        .frame(minWidth: 420, minHeight: 240)
        .toolbar {
            Button("복사", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(radio.log.joined(separator: "\n"), forType: .string)
            }
            .help("로그 전체 복사")
            Button("지우기", systemImage: "trash") { radio.log = [] }.help("로그 지우기")
        }
    }
}

struct Editor: View {
    @State var channel: Channel
    let save: (Channel) -> Void
    private let isNew: Bool
    private let official: Bool  // 주소를 방송사에서 자동으로 받는 채널
    @Environment(\.dismiss) private var dismiss

    init(channel: Channel, save: @escaping (Channel) -> Void) {
        _channel = State(initialValue: channel)
        self.save = save
        isNew = channel.name.isEmpty
        official = ["kbs:", "mbc:", "sbs:", "bsmbc:"].contains { channel.source.hasPrefix($0) }
    }

    private var valid: Bool {
        let url = URL(string: channel.source.trimmed)
        return !channel.name.trimmed.isEmpty && (official || (["http", "https"].contains(url?.scheme) && url?.host() != nil))
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("이름", text: $channel.name, prompt: Text("예: 우리동네 라디오"))
                TextField("주파수", text: $channel.freq, prompt: Text("예: 100.3"))
                if official {
                    LabeledContent("방송 주소", value: "방송사에서 자동으로 받음")
                } else {
                    TextField("방송 주소", text: $channel.source, prompt: Text("https://…"))
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("취소", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "추가" : "저장") {
                    channel.name = channel.name.trimmed
                    channel.freq = channel.freq.trimmed
                    channel.source = channel.source.trimmed
                    save(channel)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(!valid)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 420)
    }
}

@main
struct EKRadioApp: App {
    @StateObject private var radio = Radio()

    var body: some Scene {
        Window("EKRadio - ETS2 Korea Radio", id: "main") { ContentView().environmentObject(radio) }
            .defaultSize(width: 580, height: 820)
        Window("EKRadio 로그", id: "log") { LogView().environmentObject(radio) }
            .defaultSize(width: 620, height: 360)
    }
}
