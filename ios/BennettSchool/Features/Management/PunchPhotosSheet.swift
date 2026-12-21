import SwiftUI

/// The photos the kiosk took at each punch of one shift. Managers use these
/// to confirm who clocked in or out; students never see them.
struct PunchPhotosSheet: View {
    let studentName: String
    let entry: TimeclockStatusEntry

    @Environment(\.dismiss) private var dismiss
    @State private var photos: [PunchPhoto]?
    @State private var images: [String: UIImage] = [:]
    @State private var failed: Set<String> = []
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(Format.titleCase(studentName)) · \(Format.simpleDate(entry.date))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)

                    if let photos, !photos.isEmpty {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(photos) { tile($0) }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay {
                if let error {
                    message(error)
                } else if photos == nil {
                    ProgressView().tint(Theme.blush)
                } else if photos?.isEmpty == true {
                    message("No photos were saved with this shift.")
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Punch Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func tile(_ photo: PunchPhoto) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.inputRadius).fill(Theme.surfaceRaised)
                if let image = images[photo.path] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.inputRadius))
                        .accessibilityLabel("\(photo.label) photo")
                } else if failed.contains(photo.path) {
                    Label("Photo unavailable", systemImage: "photo")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                } else {
                    ProgressView().tint(Theme.blush)
                }
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)

            HStack {
                Text(photo.label)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                Spacer(minLength: 8)
                Text(Format.punchTime(photo.time))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .monospacedDigit()
            }
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.center)
            .padding(32)
    }

    private func load() async {
        guard photos == nil else { return }
        do {
            let detail = try await API.fetchShiftDetail(homebaseID: entry.homebaseID, clockIn: entry.clockIn)
            photos = detail?.photos ?? []
        } catch is CancellationError {
            return
        } catch {
            self.error = "Could not load the photos for this shift."
            return
        }

        await withTaskGroup(of: (String, UIImage?).self) { group in
            for photo in photos ?? [] {
                group.addTask { (photo.path, await Self.image(at: photo.path)) }
            }
            for await (path, image) in group {
                if let image {
                    images[path] = image
                } else {
                    failed.insert(path)
                }
            }
        }
    }

    private static func image(at path: String) async -> UIImage? {
        #if DEBUG
        if PreviewScreen.current != nil { return placeholder() }
        #endif
        guard let data = try? await API.punchPhotoData(path) else { return nil }
        return UIImage(data: data)
    }

    #if DEBUG
    /// A stand-in for real photos in CI screenshots.
    private static func placeholder() -> UIImage {
        let size = CGSize(width: 640, height: 480)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(red: 0.42, green: 0.47, blue: 0.50, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let symbol = UIImage(systemName: "person.fill")?
                .withTintColor(UIColor(white: 1, alpha: 0.55), renderingMode: .alwaysOriginal)
            symbol?.draw(in: CGRect(x: 190, y: 110, width: 260, height: 260))
        }
    }
    #endif
}
