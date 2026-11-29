import AppKit

enum AppBrand {
    static let symbol = "✍️"

    /// Monochrome ✍️ redrawn with gaps around the pen, which the emoji's alpha
    /// silhouette loses at menu-bar size. Kept identical to resources/writing-hand.svg.
    static let menuBarSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32">
          <path fill="currentColor" d="M8.04 24.54L8.52 24.18Q8.74 24.22 8.97 24Q11.5 21.67 15.4 20.11Q15.91 19.91 15.71 19.4Q15.61 19.14 15.43 19.06Q15.25 18.99 15 19.09Q12.69 20.01 10.84 21.2L12.22 19.19Q9.69 20.35 7.65 22.13Q6.22 23.38 4.97 21.95Q4.34 21.23 4.39 20.56Q4.42 20.08 4.8 19.62C4.67 18.97 4.6 18.29 4.6 17.6C4.6 16.6 4.6 15.8 4.8 15C5 12.8 7.4 11.6 9.8 11.1C10.6 10.55 11.39 10.13 12.21 9.87L6.45 18.22Q9.37 16.04 12.99 14.8Q14.3 14.35 14.98 15.19L18.05 10.73C18.72 11.11 19.34 11.55 20 12C22.6 13.6 25.8 14.8 29.4 15.2L29.4 23.4Q29.4 24.2 28.6 24.3C25.4 24.8 21.8 24.5 18.6 23.6C18 25 16.2 25.6 14.7 25C13.9 26 11.7 26.1 10.6 25.1C9.76 25.36 8.76 25.12 8.04 24.54ZM10.48 14.49L17.61 4.16C17.87 3.77 18.31 3.51 18.82 3.51C19.62 3.51 20.27 4.16 20.27 4.96C20.27 5.28 20.17 5.57 20 5.8L14.68 13.51Q13.8 13.25 12.6 13.67Q11.51 14.04 10.48 14.49ZM3.2 27.6L4.87 23.48Q6.06 24.33 7.35 23.76Z"/>
        </svg>
        """

    @MainActor static let menuBarImage: NSImage = {
        let image = NSImage(data: Data(menuBarSVG.utf8)) ?? NSImage(size: NSSize(width: 19, height: 19), flipped: false) { rect in
            let text = NSAttributedString(string: symbol, attributes: [
                .font: NSFont(name: "Apple Color Emoji", size: 17) ?? NSFont.systemFont(ofSize: 17)
            ])
            let size = text.size()
            text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
        image.size = NSSize(width: 19, height: 19)
        // A native template uses only the glyph's alpha: macOS supplies the
        // appropriate monochrome color for the current menu-bar appearance.
        image.isTemplate = true
        return image
    }()
}
