import SwiftUI
import SwipeCore
import UniformTypeIdentifiers

@main
struct SlopSwipeKeyboardApp: App {
    var body: some Scene { WindowGroup { SettingsView() } }
}

/// Text file the user's words are exported to / imported from (Files app: iCloud Drive, Google Drive, ...).
struct WordsDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText, .text] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

struct SettingsView: View {
    private let settings = SharedSettings()
    private let store = UserDictionaryStore(directory: SharedSettings.sharedDirectory())

    @State private var testText = ""
    @State private var hand = SharedSettings().hand
    @State private var spaceTh = SharedSettings().spaceAfterSwipeThai
    @State private var spaceEn = SharedSettings().spaceAfterSwipeEnglish
    @State private var haptic = SharedSettings().haptic
    @State private var trail = SharedSettings().showTrail
    @State private var debug = SharedSettings().debugScores
    @State private var height = Double(SharedSettings().heightPercent)
    @State private var boost = SharedSettings().defaultBoost

    @State private var language = DictLanguage.thai
    @State private var input = ""
    @State private var result = ""
    @State private var thaiWords: [UserDictionaryStore.Entry] = []
    @State private var englishWords: [UserDictionaryStore.Entry] = []
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmClear: DictLanguage?

    var body: some View {
        NavigationStack {
            Form {
                setupSection; tryItSection; wordsSection; optionsSection
            }
            .navigationTitle("Slop Swipe Keyboard")
            .onAppear(perform: reload)
            .fileExporter(isPresented: $exporting, document: WordsDocument(text: store.exportText()), contentType: .plainText, defaultFilename: "swipe-keyboard-my-words") { r in
                switch r { case .success: result = "ส่งออก \(store.entries().count) คำแล้ว"; case .failure(let e): result = "ส่งออกไม่สำเร็จ: \(e.localizedDescription)" }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text, .data]) { r in importFile(r) }
            .confirmationDialog("ลบคำทั้งหมดของภาษานี้?", isPresented: Binding(get: { confirmClear != nil }, set: { if !$0 { confirmClear = nil } }), titleVisibility: .visible) {
                Button("ลบ", role: .destructive) { if let l = confirmClear { store.clear(l); reload() }; confirmClear = nil }
            }
        }
    }

    // ---- 1. setup ---------------------------------------------------------------------------------------------
    private var setupSection: some View {
        Section("1. เปิดใช้คีย์บอร์ด") {
            Text("ไปที่ การตั้งค่า › ทั่วไป › คีย์บอร์ด › คีย์บอร์ด › เพิ่มคีย์บอร์ดใหม่ แล้วเลือก Slop Swipe Keyboard ไม่ต้องเปิด “อนุญาตการเข้าถึงอย่างเต็มรูปแบบ”")
                .font(.footnote)
            Button("เปิดการตั้งค่า") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
        }
    }

    private var tryItSection: some View {
        Section("ลองพิมพ์ (กดไอคอนลูกโลกเพื่อสลับเป็น Slop Swipe Keyboard)") {
            TextField("พิมพ์ที่นี่", text: $testText, axis: .vertical).lineLimit(3...6)
        }
    }

    // ---- 2. my words ------------------------------------------------------------------------------------------
    private var wordsSection: some View {
        Section("2. คำศัพท์ของฉัน") {
            Text("แยกตามภาษา: คำไทยใช้ตอน swipe บนแป้นไทย คำอังกฤษใช้บนแป้นอังกฤษ เลือกภาษาแล้วเพิ่มคำบรรทัดละคำ จะใส่น้ำหนัก (boost) ต่อท้ายก็ได้ เช่น “สวัสดี 6”")
                .font(.footnote)
            Picker("ภาษา", selection: $language) { Text("ไทย").tag(DictLanguage.thai); Text("English").tag(DictLanguage.english) }.pickerStyle(.segmented)
            TextEditor(text: $input).frame(minHeight: 80).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("เพิ่มคำ") {
                let r = store.add(input, only: language); input = ""
                result = "เพิ่ม \(r.added) คำ, อัปเดต \(r.updated) คำ" + (r.rejected.isEmpty ? "" : "\nใช้ไม่ได้ \(r.rejected.count) คำ: " + r.rejected.map { "\($0.0) (\($0.1))" }.joined(separator: "; "))
                reload()
            }
            if !result.isEmpty { Text(result).font(.footnote) }
            HStack {
                Button("ส่งออกไป Drive") { exporting = true }
                Spacer()
                Button("นำเข้าจาก Drive") { importing = true }
            }.buttonStyle(.bordered)
            Text("เลือก Google Drive (หรือ iCloud Drive) จากหน้าต่างไฟล์ของระบบ ต้องติดตั้งแอป Drive และเปิดใน Files นำเข้าจะรวมกับคำที่มีอยู่ คำซ้ำจะอัปเดต boost").font(.footnote)
            wordList("คำไทย", thaiWords, .thai)
            wordList("คำอังกฤษ", englishWords, .english)
        }
    }

    @ViewBuilder private func wordList(_ title: String, _ list: [UserDictionaryStore.Entry], _ lang: DictLanguage) -> some View {
        HStack {
            Text("\(title): \(list.count) คำ" + (list.isEmpty ? " (ยังไม่มี)" : "")).bold()
            Spacer()
            if !list.isEmpty { Button("ล้าง", role: .destructive) { confirmClear = lang }.buttonStyle(.borderless) }
        }
        ForEach(list, id: \.word) { e in
            HStack {
                Text(e.word).font(.title3)
                Spacer()
                Text(e.boost == nil ? "boost: ค่าเริ่มต้น" : "boost: \(e.boost! == e.boost!.rounded() ? String(Int(e.boost!)) : String(e.boost!))").font(.caption).foregroundStyle(.secondary)
            }
            .swipeActions { Button("ลบ", role: .destructive) { store.remove(e.word); reload() } }
        }
    }

    // ---- 3. options ----------------------------------------------------------------------------------------------
    private var optionsSection: some View {
        Section("3. ตัวเลือก") {
            if UIDevice.current.userInterfaceIdiom != .pad {
                Picker("การจัดแป้น", selection: $hand) {
                    Text("กลาง").tag(Hand.center); Text("ถนัดซ้าย").tag(Hand.left); Text("ถนัดขวา").tag(Hand.right)
                }.pickerStyle(.segmented).onChange(of: hand) { settings.hand = $0 }
                Text("ถนัดซ้าย/ขวา: ชิดขอบจอ เว้นขอบประมาณ 1/4 ปุ่ม").font(.footnote)
            }
            Toggle("เว้นวรรคอัตโนมัติหลัง swipe (ไทย)", isOn: $spaceTh).onChange(of: spaceTh) { settings.spaceAfterSwipeThai = $0 }
            Toggle("เว้นวรรคอัตโนมัติหลัง swipe (อังกฤษ)", isOn: $spaceEn).onChange(of: spaceEn) { settings.spaceAfterSwipeEnglish = $0 }
            Toggle("สั่นเบาๆ ตอนแตะ", isOn: $haptic).onChange(of: haptic) { settings.haptic = $0 }
            Toggle("แสดงเส้นทาง swipe", isOn: $trail).onChange(of: trail) { settings.showTrail = $0 }
            Toggle("แสดงคะแนนของแต่ละคำ (สำหรับเทสต์)", isOn: $debug).onChange(of: debug) { settings.debugScores = $0 }
            VStack(alignment: .leading) {
                Text("ความสูงแป้น: \(Int(height))%")
                Slider(value: $height, in: 80...140, step: 1).onChange(of: height) { settings.heightPercent = Int($0) }
            }
            Stepper("น้ำหนักเริ่มต้นของคำของฉัน (boost): \(Int(boost))", value: $boost, in: 0...20, step: 1).onChange(of: boost) { settings.defaultBoost = $0 }
        }
    }

    private func reload() { thaiWords = store.entries(.thai); englishWords = store.entries(.english) }

    private func importFile(_ r: Result<URL, Error>) {
        do {
            let url = try r.get()
            let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            let rep = store.add(text)
            result = "นำเข้า: เพิ่ม \(rep.added) คำ, อัปเดต \(rep.updated) คำ" + (rep.rejected.isEmpty ? "" : "\nใช้ไม่ได้ \(rep.rejected.count) คำ: " + rep.rejected.prefix(10).map { "\($0.0) (\($0.1))" }.joined(separator: "; "))
            reload()
        } catch { result = "นำเข้าไม่สำเร็จ: \(error.localizedDescription)" }
    }
}
