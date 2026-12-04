import SwiftUI
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

/// Your picture: a photo, else a chosen icon, else initials, on your chosen color.
struct Avatar: View {
    let profile: Profile
    var size: CGFloat = 28
    var body: some View {
        let c = goalColor(profile.color ?? 4)
        ZStack {
            if let d = profile.photo, let img = Avatar.image(d) {
                img.resizable().scaledToFill()
            } else {
                Circle().fill(c.gradient)
                if let s = profile.symbol { Image(systemName: s).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(.white) }
                else { Text(profile.initials.isEmpty ? "?" : profile.initials).font(.app(size: size * 0.38, weight: .bold)).foregroundStyle(.white) }
            }
        }
        .frame(width: size, height: size).clipShape(.circle)
        .overlay { Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1) }
        .accessibilityLabel(profile.name.isEmpty ? "Account" : profile.name)
    }
    static func image(_ d: Data) -> Image? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return Image(decorative: cg, scale: 1)
    }
    /// Shrinks any picked photo to a 256-pixel JPEG so it stays small in your synced data.
    static func shrink(_ d: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256,
                                                                    kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, cg, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(dst) ? out as Data : nil
    }
    static let symbols = ["person.fill", "graduationcap.fill", "book.closed.fill", "pencil.and.scribble", "brain.head.profile", "leaf.fill", "mountain.2.fill",
                          "sun.max.fill", "moon.stars.fill", "flame.fill", "bolt.fill", "star.fill", "heart.fill", "music.note", "paintpalette.fill", "camera.fill",
                          "figure.run", "bicycle", "dumbbell.fill", "cup.and.saucer.fill", "pawprint.fill", "globe.americas.fill", "location.north.fill", "sparkles"]
}

struct AvatarEditor: View {
    @State private var store = Store.shared
    @State private var pick: PhotosPickerItem?
    var body: some View {
        let p = store.data.prefs.profile ?? Profile()
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Avatar(profile: p, size: 64)
                VStack(alignment: .leading, spacing: 6) {
                    PhotosPicker(p.photo == nil ? "Choose Photo" : "Change Photo", selection: $pick, matching: .images)
                    if p.photo != nil || p.symbol != nil { Button("Use Initials") { edit { $0.photo = nil; $0.symbol = nil } } }
                }
            }
            Text("Icon").font(.overline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 8)], spacing: 8) {
                ForEach(Avatar.symbols, id: \.self) { s in
                    let on = p.photo == nil && p.symbol == s
                    Button { edit { $0.symbol = s; $0.photo = nil } } label: {
                        Image(systemName: s).font(.system(size: 15, weight: .semibold)).frame(width: 36, height: 36)
                            .foregroundStyle(on ? Color.onBrand : .primary).background(on ? Color.brand : Color.primary.opacity(0.06), in: .circle)
                    }.buttonStyle(.plain).accessibilityLabel(s)
                }
            }
            Text("Color").font(.overline).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(0..<goalPalette.count, id: \.self) { i in
                    Button { edit { $0.color = i } } label: {
                        Circle().fill(goalColor(i)).frame(width: 26, height: 26)
                            .overlay { if (p.color ?? 4) == i { Circle().strokeBorder(.primary, lineWidth: 2).padding(-4) } }
                    }.buttonStyle(.plain).accessibilityLabel(goalColorNames[i])
                }
            }
        }
        .padding(.vertical, 6)
        .onChange(of: pick) {
            guard let item = pick else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let small = Avatar.shrink(d) { edit { $0.photo = small } }
                pick = nil
            }
        }
    }
    private func edit(_ f: (inout Profile) -> Void) {
        var p = store.data.prefs.profile ?? Profile(); f(&p)
        withAnimation(.snappy) { store.data.prefs.profile = p }
    }
}
