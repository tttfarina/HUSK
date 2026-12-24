import SwiftUI
import ShoppingCore

/// A new dish (a link, a photographed page or a name) or a new list (a name, or the products of the moment).
struct NewReadyList: View {
    let model: CoursesModel
    let isDish: Bool
    let onCreated: (UUID) -> Void

    @State private var text = ""
    @State private var isReading = false
    @State private var reading: Task<Void, Never>?
    @State private var note: LocalizedStringKey?
    @State private var isScanning = false
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.l) {
            Text(isDish ? "courses.newDish" : "courses.newList").font(DSFont.title).accessibilityAddTraits(.isHeader)
            TextField(text: $text) { Text(isDish ? "courses.newDish.hint" : "courses.newList.hint") }
                .font(DSFont.title3.weight(.regular))
                .focused($isWriting)
                .submitLabel(.done)
                .onSubmit(create)
                .disabled(isReading)
                .padding(.vertical, DSSpace.s)
                .overlay(alignment: .bottom) { Rectangle().fill(DSColor.flame).frame(height: 1.5) }
            if isDish, !isReading, RecipeReader.link(in: text) != nil {
                Text("courses.link.direct").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
            }
            if isReading { Text("courses.reading").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary) }
            if let note { Text(note).font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary) }
            if isDish {
                if PaperScanner.isAvailable { row("courses.photo", "scan") { isScanning = true } }
            } else if !model.prepared.isEmpty {
                row("courses.keepCurrent", "list") { if let id = model.createFromPrepared() { onCreated(id) } }
            }
            Spacer(minLength: 0)
        }
        .padding(DSSpace.page)
        .foregroundStyle(DSColor.textPrimary)
        .background(DSColor.sheet.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { isWriting = true }
        .onDisappear { reading?.cancel() }
        .fullScreenCover(isPresented: $isScanning) {
            PaperScanner { lines in
                isScanning = false
                read(lines)
            }
            .ignoresSafeArea()
        }
    }

    private func row(_ title: LocalizedStringKey, _ drawing: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DSSpace.m) {
                Drawing(drawing, .line, size: 20)
                Text(title).font(DSFont.callout)
                Spacer()
                Drawing("r", .line, size: 15).foregroundStyle(DSColor.textSecondary)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isReading)
    }

    private func create() {
        let written = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !written.isEmpty else { return }
        guard isDish, let link = RecipeReader.link(in: written) else {
            if let id = model.create(written, isDish: isDish) { onCreated(id) }
            return
        }
        isReading = true
        note = nil
        reading = Task { @MainActor in
            let recipe = await RecipePage.read(link)
            // The sheet was closed meanwhile: nothing is created behind the person's back.
            guard !Task.isCancelled else { return }
            isReading = false
            if let recipe, let id = model.create(recipe) { onCreated(id) } else { note = "courses.linkFailed" }
        }
    }

    /// The first line is the name, the others the ingredients. Everything can be corrected afterwards.
    private func read(_ lines: [String]) {
        guard let first = lines.first else { return }
        let products = RecipeReader.lines(sheet: Array(lines.dropFirst()))
        if let id = model.create(String(first.prefix(ShoppingLimits.nameMaxLength)), isDish: true, lines: products) {
            onCreated(id)
        }
    }
}

/// Opens the page whose link was pasted, on the site itself: no server of ours, no cookie, nothing about the person.
enum RecipePage {
    private static let maxBytes = 4_000_000

    /// A page may send elsewhere, but only to another secure public address.
    private final class SafeRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(request.url.map(RecipeReader.isPublicPage) == true ? request : nil)
        }
    }

    static func read(_ link: URL) async -> ReadRecipe? {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 20
        settings.httpShouldSetCookies = false
        let session = URLSession(configuration: settings, delegate: SafeRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (bytes, response) = try? await session.bytes(from: link),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url.map(RecipeReader.isPublicPage) == true, http.mimeType?.contains("html") == true else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= maxBytes { break }
            }
        } catch { return nil }
        return RecipeReader.recipe(html: String(decoding: data, as: UTF8.self))
    }
}
