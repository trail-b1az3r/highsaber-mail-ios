import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A mail that is being written.
struct Draft: Identifiable {
    enum Answer: String { case reply, all, forward }
    let id = UUID()
    var about: Int?
    var answer: Answer?
    var to = "", cc = "", bcc = "", subject = "", text = ""
    var files: [File] = []

    struct File: Identifiable {
        let id = UUID()
        let name: String, type: String
        let data: Data
    }

    /// As a web form, which is what the mailbox reads
    func form(boundary: String) -> Data {
        var body = Data()
        func part(_ head: String, _ data: Data) {
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; \(head)\r\n\r\n".utf8) + data + Data("\r\n".utf8)
        }
        var fields = ["to": to, "cc": cc, "bcc": bcc, "subject": subject, "text": text, "do": "send"]
        if let about { fields["about"] = String(about) }
        if let answer { fields["kind"] = answer.rawValue }
        // The files of a mail that is passed on go with it
        if answer == .forward { fields["with"] = "1" }
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) { part("name=\"\(name)\"", Data(value.utf8)) }
        for file in files {
            // One code point after the other, as Swift takes a line break of two for one character
            let name = String(String.UnicodeScalarView(file.name.unicodeScalars.map { "\"\\\r\n".unicodeScalars.contains($0) ? "_" : $0 }))
            part("name=\"files\"; filename=\"\(name)\"\r\nContent-Type: \(file.type)", file.data)
        }
        return body + Data("--\(boundary)--\r\n".utf8)
    }
}

struct WriteView: View {
    @State var draft: Draft
    @Environment(Mailbox.self) private var mailbox
    @Environment(\.dismiss) private var dismiss
    @State private var pictures: [PhotosPickerItem] = []
    @State private var choosesFile = false
    @State private var busy = false
    @State private var asks = false
    @State private var problem: String?
    @State private var start = ""
    @FocusState private var writes: Bool

    private var isTouched: Bool { draft.text != start || !draft.files.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                if let problem { Text(problem).foregroundStyle(.red) }
                Section {
                    address("To", $draft.to)
                    address("CC", $draft.cc)
                    address("BCC", $draft.bcc)
                    LabeledContent("Subject") { TextField("Subject", text: $draft.subject, prompt: Text("")) }
                } footer: { Text("Put commas between several addresses. Nobody else sees who is in BCC.") }
                Section {
                    TextField("Your mail", text: $draft.text, axis: .vertical).lineLimit(8...).focused($writes)
                } footer: { Text("**bold**, *italic*, [a link](https://example.com) and YouTube links work.") }
                Section {
                    ForEach(draft.files) { file in
                        Label("\(file.name), \(file.data.count.formatted(.byteCount(style: .file)))", systemImage: file.type.hasPrefix("image/") ? "photo" : "doc").lineLimit(1)
                    }
                    .onDelete { draft.files.remove(atOffsets: $0) }
                    PhotosPicker("Add pictures", selection: $pictures, maxSelectionCount: 10, matching: .images)
                    Button("Add a file") { choosesFile = true }
                }
            }
            .navigationTitle(draft.answer == nil ? "New mail" : draft.answer == .forward ? "Forward" : "Reply")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if isTouched { asks = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Send", action: send).disabled((draft.to + draft.cc + draft.bcc).isEmpty) }
                }
            }
            .interactiveDismissDisabled(isTouched || busy)
            .confirmationDialog("Throw this mail away?", isPresented: $asks, titleVisibility: .visible) { Button("Throw away", role: .destructive) { dismiss() } }
            .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.item], allowsMultipleSelection: true, onCompletion: add)
            .onChange(of: pictures) { _, new in if !new.isEmpty { Task { await add(new) } } }
            .onAppear { start = draft.text; writes = draft.answer != nil && draft.answer != .forward }
        }
    }

    private func address(_ name: String, _ text: Binding<String>) -> some View {
        LabeledContent(name) {
            TextField(name, text: text, prompt: Text("")).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }

    private func add(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { problem = "A picture couldn't be read."; continue }
            // Pictures of the camera are HEIC, which many mail programs can't show
            let known = item.supportedContentTypes.first { [.png, .jpeg, .gif, .webP].contains($0) }
            if let known { draft.files.append(.init(name: "picture-\(draft.files.count + 1).\(known.preferredFilenameExtension ?? "jpg")", type: known.preferredMIMEType ?? "image/jpeg", data: data)) }
            else if let picture = UIImage(data: data)?.jpegData(compressionQuality: 0.85) { draft.files.append(.init(name: "picture-\(draft.files.count + 1).jpg", type: "image/jpeg", data: picture)) }
            else { problem = "A picture couldn't be read." }
        }
        pictures = []
    }

    private func add(_ result: Result<[URL], Error>) {
        for address in (try? result.get()) ?? [] {
            let may = address.startAccessingSecurityScopedResource()
            defer { if may { address.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: address) else { problem = "\(address.lastPathComponent) couldn't be read."; continue }
            draft.files.append(.init(name: address.lastPathComponent, type: UTType(filenameExtension: address.pathExtension)?.preferredMIMEType ?? "application/octet-stream", data: data))
        }
    }

    private func send() {
        busy = true
        Task {
            defer { busy = false }
            do { try await mailbox.send(draft); dismiss() } catch { problem = error.localizedDescription }
        }
    }
}
