import Cocoa

private let iTunesCoverSize: CGFloat = 300
private let filenamesPboardType = NSPasteboard.PasteboardType("NSFilenamesPboardType")

@objc(CoverImageView)
class CoverImageView: NSView {

    @objc var coverImage: NSImage? {
        get { _coverImage }
        set {
            _coverImage = newValue
            updateScaledImage()
        }
    }

    @objc var coverImageFilename: String? {
        didSet {
            guard let path = coverImageFilename else {
                coverImage = nil
                return
            }
            guard let img = NSImage(contentsOfFile: path) else {
                coverImageFilename = nil
                coverImage = nil
                return
            }
            _coverImage = img
            updateScaledImage()
        }
    }

    private var _coverImage: NSImage?
    private var scaledImage: NSImage?
    private var highlighted = false
    private let highlightedColor = NSColor.black
    private let normalColor = NSColor(calibratedWhite: 0.4, alpha: 1.0)
    private let placeholderText = NSLocalizedString("⌘ + I\nor\nDrag Image Here", comment:"")
    private var textAttributes: [NSAttributedString.Key: Any] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        textAttributes = [
            .font: NSFont(name: "Helvetica", size: 24) ?? NSFont.systemFont(ofSize: 24),
            .paragraphStyle: style
        ]
        let imageTypes = NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) }
        registerForDraggedTypes([.fileURL, filenamesPboardType] + imageTypes)
    }

    @objc func resetImage() {
        _coverImage = nil
        scaledImage = nil
        coverImageFilename = nil
        needsDisplay = true
    }

    @objc var haveCover: Bool { _coverImage != nil }

    @objc var shouldConvert: Bool {
        guard let filename = coverImageFilename else { return true }
        let ext = (filename as NSString).pathExtension.lowercased()
        return ext != "jpg" && ext != "jpeg" && ext != "png"
    }

    private func updateScaledImage() {
        guard let image = _coverImage,
              let copy = image.copy() as? NSImage else {
            scaledImage = nil
            needsDisplay = true
            return
        }
        guard let rep = copy.representations.first else {
            scaledImage = copy
            needsDisplay = true
            return
        }
        let origSize: NSSize
        if rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
            origSize = NSSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        } else {
            origSize = copy.size
        }
        guard origSize.width > 0 && origSize.height > 0 else {
            scaledImage = copy
            needsDisplay = true
            return
        }
        copy.size = origSize

        if origSize.width > iTunesCoverSize || origSize.height > iTunesCoverSize {
            let scaledSize: NSSize
            if origSize.width > origSize.height {
                scaledSize = NSSize(width: iTunesCoverSize,
                                   height: origSize.height * iTunesCoverSize / origSize.width)
            } else {
                scaledSize = NSSize(width: origSize.width * iTunesCoverSize / origSize.height,
                                   height: iTunesCoverSize)
            }
            let scaled = NSImage(size: scaledSize)
            scaled.lockFocus()
            NSGraphicsContext.current?.imageInterpolation = .high
            copy.draw(in: NSRect(origin: .zero, size: scaledSize),
                      from: NSRect(origin: .zero, size: origSize),
                      operation: .sourceOver, fraction: 1.0)
            scaled.unlockFocus()
            scaledImage = scaled
        } else {
            scaledImage = copy.copy() as? NSImage
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if let img = scaledImage {
            let imgSize = img.size
            let origin = NSPoint(x: (bounds.width - imgSize.width) / 2,
                                 y: (bounds.height - imgSize.height) / 2)
            img.draw(at: origin, from: NSRect(origin: .zero, size: imgSize),
                     operation: .sourceOver, fraction: 1.0)
        } else {
            let color = highlighted ? highlightedColor : normalColor
            var attrs = textAttributes
            attrs[.foregroundColor] = color

            let borderWidth: CGFloat = 4.0
            var bgRect = bounds.insetBy(dx: borderWidth / 2, dy: borderWidth / 2).integral
            bgRect.origin.x += 0.5
            bgRect.origin.y += 0.5

            let minX = bgRect.minX, midX = bgRect.midX, maxX = bgRect.maxX
            let minY = bgRect.minY, midY = bgRect.midY, maxY = bgRect.maxY
            let radius: CGFloat = 25.0

            let path = NSBezierPath()
            path.move(to: NSPoint(x: midX, y: minY))
            path.appendArc(from: NSPoint(x: maxX, y: minY), to: NSPoint(x: maxX, y: midY), radius: radius)
            path.appendArc(from: NSPoint(x: maxX, y: maxY), to: NSPoint(x: midX, y: maxY), radius: radius)
            path.appendArc(from: NSPoint(x: minX, y: maxY), to: NSPoint(x: minX, y: midY), radius: radius)
            path.appendArc(from: bgRect.origin, to: NSPoint(x: midX, y: minY), radius: radius)
            path.close()

            color.set()
            path.lineWidth = borderWidth
            path.setLineDash([5.0, 2.0], count: 2, phase: 0.0)
            path.lineCapStyle = .round
            path.stroke()

            let str = placeholderText as NSString
            let strSize = str.size(withAttributes: attrs)
            let strRect = NSRect(x: bounds.origin.x + (bounds.width - strSize.width) / 2,
                                 y: bounds.origin.y + (bounds.height - strSize.height) / 2,
                                 width: strSize.width, height: strSize.height)
            str.draw(in: strRect, withAttributes: attrs)
        }
    }

    // MARK: - Drag & Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource as? NSView !== self else { return [] }
        let pb = sender.draggingPasteboard
        if let items = pb.pasteboardItems, items.count > 1 { return [] }

        let canReadFileURL = pb.canReadObject(forClasses: [NSURL.self],
                                              options: [.urlReadingFileURLsOnly: true])
        let canReadImage = pb.canReadObject(forClasses: [NSImage.self], options: nil)
        let canReadLegacyFiles: Bool = {
            guard !canReadFileURL,
                  pb.availableType(from: [filenamesPboardType]) != nil else {
                return false
            }
            if let files = pb.propertyList(forType: filenamesPboardType) as? [String] {
                return files.count == 1
            }
            return true
        }()

        guard canReadFileURL || canReadImage || canReadLegacyFiles else { return [] }

        let mask = sender.draggingSourceOperationMask
        let operation: NSDragOperation
        if mask.contains(.generic) {
            operation = .generic
        } else if mask.contains(.copy) {
            operation = .copy
        } else if mask.contains(.link) {
            operation = .link
        } else if mask.contains(.move) {
            operation = .move
        } else {
            return []
        }

        highlighted = true
        needsDisplay = true
        return operation
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        highlighted = false
        needsDisplay = true
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer {
            highlighted = false
            needsDisplay = true
        }
        let pb = sender.draggingPasteboard

        if let urls = pb.readObjects(forClasses: [NSURL.self],
                                     options: [.urlReadingFileURLsOnly: true]) as? [NSURL],
           !urls.isEmpty {
            guard urls.count == 1 else { return false }
            let path = (urls[0].filePathURL ?? (urls[0] as URL)).path
            if NSImage(contentsOfFile: path) != nil {
                coverImageFilename = path
                return _coverImage != nil
            }
        }

        if pb.availableType(from: [filenamesPboardType]) != nil,
           let files = pb.propertyList(forType: filenamesPboardType) as? [String],
           !files.isEmpty {
            guard files.count == 1, let path = files.first else { return false }
            if NSImage(contentsOfFile: path) != nil {
                coverImageFilename = path
                return _coverImage != nil
            }
        }

        if let images = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let img = images.first {
            resetImage()
            _coverImage = img
            updateScaledImage()
            return true
        }

        if let img = NSImage(pasteboard: pb) {
            resetImage()
            _coverImage = img
            updateScaledImage()
            return true
        }

        return false
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        highlighted = false
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        guard let chars = event.characters, let scalar = chars.unicodeScalars.first else {
            super.keyDown(with: event)
            return
        }
        let ch = Int(scalar.value)
        if ch == NSDeleteFunctionKey || ch == NSDeleteCharFunctionKey || ch == 0x7F {
            resetImage()
        } else {
            super.keyDown(with: event)
        }
    }

    override var acceptsFirstResponder: Bool { true }
}
