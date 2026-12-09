import AppKit
import UniformTypeIdentifiers

/// Images pasted / dropped onto the island are saved as PNGs in a cache folder and handed to Claude
/// as file paths at the end of the message (Claude Code reads image paths with its Read tool).
enum ImageAttachments {
    static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Emberbit/images", isDirectory: true)
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp"]

    static func isImageFile(_ url: URL) -> Bool { imageExtensions.contains(url.pathExtension.lowercased()) }

    /// True when ⌘V should attach an image instead of pasting text: raw image data with no plain text,
    /// or copied image files (Finder).
    static func pasteboardHasImage(_ pb: NSPasteboard = .general) -> Bool {
        if !imageFileURLs(pb).isEmpty { return true }
        let types = pb.types ?? []
        let hasImageData = types.contains(.png) || types.contains(.tiff)
        return hasImageData && !types.contains(.string)
    }

    private static func imageFileURLs(_ pb: NSPasteboard) -> [URL] {
        let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter(isImageFile)
    }

    /// Saves whatever image the pasteboard holds; returns the cached PNG paths.
    static func save(from pb: NSPasteboard = .general) -> [URL] {
        let files = imageFileURLs(pb)
        if !files.isEmpty { return save(fileURLs: files) }
        guard let image = NSImage(pasteboard: pb) else { return [] }
        return save(image: image).map { [$0] } ?? []
    }

    static func save(fileURLs: [URL]) -> [URL] {
        fileURLs.filter(isImageFile).compactMap { url in
            NSImage(contentsOf: url).flatMap(save(image:))
        }
    }

    /// Writes a PNG with a space-free name (paths are passed to the terminal unquoted).
    static func save(image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "emberbit-\(Int(Date().timeIntervalSince1970 * 1000))-\(Int.random(in: 100...999)).png"
        let url = directory.appendingPathComponent(name)
        do { try png.write(to: url, options: .atomic) } catch { return nil }
        return url
    }

    /// Message text with image paths appended.
    static func compose(_ text: String, _ urls: [URL]) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urls.isEmpty else { return t }
        let paths = urls.map { $0.path.replacingOccurrences(of: " ", with: "\\ ") }.joined(separator: " ")
        return t.isEmpty ? paths : "\(t) \(paths)"
    }

    /// Removes cached images older than a week.
    static func cleanup(olderThan days: Double = 7) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let limit = Date().addingTimeInterval(-days * 86_400)
        for url in items {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if date < limit { try? fm.removeItem(at: url) }
        }
    }

    static func pickFiles() -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.prompt = "Ekle"
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? save(fileURLs: panel.urls) : []
    }
}
