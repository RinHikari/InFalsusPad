import Foundation
import SwiftUI
import UIKit

final class BackgroundImageStore: ObservableObject {
    @Published private(set) var cachedImage: UIImage?

    private static let maxLongEdge: CGFloat = 2560.0

    static var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("custom_bg.jpg")
    }

    init() {
        loadFromDiskIfPresent()
    }

    func loadFromDiskIfPresent() {
        let url = Self.fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            cachedImage = nil
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let data = try? Data(contentsOf: url),
                  let image = UIImage(data: data) else {
                DispatchQueue.main.async {
                    self?.cachedImage = nil
                }
                return
            }
            DispatchQueue.main.async {
                self?.cachedImage = image
            }
        }
    }

    func importImageData(_ rawData: Data, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let source = UIImage(data: rawData) else {
                DispatchQueue.main.async { completion(false) }
                return
            }

            let normalized = Self.downscaleProportionally(source, maxLongEdge: Self.maxLongEdge)
            guard let jpegData = normalized.jpegData(compressionQuality: 0.92) else {
                DispatchQueue.main.async { completion(false) }
                return
            }

            do {
                try jpegData.write(to: Self.fileURL, options: .atomic)
                DispatchQueue.main.async {
                    self?.cachedImage = normalized
                    completion(true)
                }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }
    }

    func clearPhoto() {
        let url = Self.fileURL
        try? FileManager.default.removeItem(at: url)
        cachedImage = nil
    }

    private static func downscaleProportionally(_ image: UIImage, maxLongEdge: CGFloat) -> UIImage {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        let longEdge = max(pixelW, pixelH)

        let targetSize: CGSize
        if longEdge > maxLongEdge && longEdge > 0 {
            let ratio = maxLongEdge / longEdge
            targetSize = CGSize(
                width: max(1, (pixelW * ratio).rounded()),
                height: max(1, (pixelH * ratio).rounded())
            )
        } else {
            targetSize = CGSize(
                width: max(1, pixelW.rounded()),
                height: max(1, pixelH.rounded())
            )
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

enum ThemeWindowSync {
    /// Single official theme driver for the entire app: updates `UIWindow.overrideUserInterfaceStyle`
    /// directly with NO `UIView.transition` snapshot and NO duplicate SwiftUI `.preferredColorScheme`,
    /// guaranteeing synchronized updates across Liquid Glass, Popover/Form, and UIKit playfield traits.
    static func apply(themeMode: Int) {
        let style: UIUserInterfaceStyle
        switch themeMode {
        case 1:
            style = .light
        case 2:
            style = .dark
        default:
            style = .unspecified
        }

        let performApply = {
            var targets: [UIWindow] = []
            if let appWindow = (UIApplication.shared.delegate as? AppDelegate)?.window {
                targets.append(appWindow)
            }
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    if !targets.contains(where: { $0 === window }) {
                        targets.append(window)
                    }
                }
            }
            for window in targets {
                if window.overrideUserInterfaceStyle != style {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }

        if Thread.isMainThread {
            performApply()
        } else {
            DispatchQueue.main.async(execute: performApply)
        }
    }
}
