import AppKit
import Foundation
import Sparkle
import SwiftUI
import Testing
@testable import Compositor

/// The String Catalog and the dialogs it fills, both checked inside the app host.
///
/// Two failures a green suite used to hide: a bare `%` in a translation, which the format routine eats, and a `%@`
/// handed an `Int`, which ends the process — Canvas Size and Image Size opened that way while every other test passed.

/// Whether the app host resolved Chinese. CI's runners are English, and only the two tests that ask the running app
/// what it shows depend on it; the table checks read a named localization and hold either way.
private let hostSpeaksChinese = localizedString("Exposure") != "Exposure"

@MainActor
struct LocalizationTests {
    /// A compiled table, read by localization rather than by the interface language, so the checks say the same thing
    /// whatever language the host happens to resolve.
    private func table(_ localization: String) throws -> [String: String] {
        let url = try #require(Bundle.main.url(forResource: "Localizable", withExtension: "strings",
                                               subdirectory: nil, localization: localization))
        let plist = try PropertyListSerialization.propertyList(from: try Data(contentsOf: url), options: [], format: nil)
        let entries = try #require(plist as? [String: String], "\(localization) table isn't key/value strings")
        #expect(!entries.isEmpty)
        return entries
    }

    /// The conversions a format string will consume, `%%` left out because it stands for the sign itself. Anything
    /// else after a `%` counts as one: a translation that means 100% but writes `%` swallows the next character
    /// instead, and `%d` never survives this app's `localized(_:)`, which stringifies every argument to `NSString`.
    private func conversions(_ text: String) -> [String] {
        var found: [String] = []
        var rest = Substring(text[...])
        while let mark = rest.firstIndex(of: "%") {
            rest = rest[rest.index(after: mark)...]
            guard let sign = rest.first else { found.append("%<end>"); break }
            rest = rest[rest.index(after: rest.startIndex)...]
            found.append(sign == "%" ? "" : sign == "@" ? "%@" : "%\(sign)")
        }
        return found.filter { !$0.isEmpty }
    }

    @Test func translatedFormatStringsTakeTheArgumentsTheirKeysDo() throws {
        // Only a key with a `%@` is handed to `String(format:)` — `localized(_:)` is the sole caller and this app's
        // keys are all `%@`. A plain `%` elsewhere (100%, 300%) is text SwiftUI or AppKit shows as written, so it
        // isn't a conversion and must not be held to one.
        let english = try table("en")
        for (key, value) in try table("zh-Hans").sorted(by: { $0.key < $1.key }) {
            guard let source = english[key] else { Issue.record("\(key) isn't in the English table"); continue }
            #expect(!value.isEmpty, "\(key) translates to nothing")
            guard conversions(source).contains("%@") else {
                #expect(!conversions(value).contains("%@"), "\(key) → \(value) invents a placeholder the key doesn't have")
                continue
            }
            #expect(conversions(source) == conversions(value), "\(key) → \(value): \(conversions(source)) ≠ \(conversions(value))")
            #expect(conversions(value).allSatisfy { $0 == "%@" }, "\(key) → \(value) uses a conversion NSString can't fill")
        }
    }

    @Test func theConversionCheckIsNotBlind() {
        // A negative control for the test above: the mistakes it exists to catch do get caught.
        #expect(conversions("At 100%% each pixel") == [], "an escaped percent read as a conversion")
        #expect(conversions("在 100% 时每像素") == ["% "])
        #expect(conversions("Current: %@ × %@ pixels") == ["%@", "%@"])
        #expect(conversions("%@ of %@.") != conversions("%@的"), "a translation that dropped a conversion")
        #expect(conversions("缩小到 %d") == ["%d"], "a conversion NSString arguments don't satisfy")
    }

    @Test func everyFormatTranslationAppliesWithTheArgumentsTheAppPasses() throws {
        // What `localized(_:)` does: every argument becomes an `NSString`, because `%@` handed an `Int` crashes.
        // Filling each translated format string that way is what opening the dialog does.
        let english = try table("en")
        for (key, value) in try table("zh-Hans").sorted(by: { $0.key < $1.key }) where conversions(english[key] ?? "").contains("%@") {
            let filled = String(format: value, arguments: Array(repeating: "7" as NSString, count: conversions(value).count))
            #expect(!filled.contains("%@"), "\(key) → \(value) left a conversion unfilled")
        }
    }

    @Test(.enabled(if: hostSpeaksChinese)) func theInterpolatedDialogLinesHoldTheirNumbers() {
        // Canvas Size's and Image Size's lines, with the `Int` arguments they really take.
        #expect(localized("Current: %@ × %@ pixels", 400, 300).contains("400"))
        #expect(localized("New: %@ × %@ pixels · %@ uncompressed", 800, 600, "1.83 MB").contains("800"))
        #expect(localized("Final dimensions must be 1–%@ pixels per side.", 30_000).contains("30"))
        #expect(localized("%@ uncompressed RGBA canvas", "1.83 MB").contains("1.83"))
        #expect(!localized("%@ of %@.", localizedString("Hue"), localizedString("Reds")).contains("%@"))
        #expect(localized("%@. Double-click to reset.", localizedString("Exposure")).contains(localizedString("Exposure")))
    }

    @Test(.enabled(if: hostSpeaksChinese)) func labelsThatReachTheUIThroughAVariableAreTranslated() {
        // Neither `Text(aString)` nor `.help(aString)` nor AppKit's `toolTip` looks anything up, so these all ride on
        // a lookup made on the way in: Canvas Size's anchor grid, and the slider titles and tips a sheet's own
        // helper takes as a `String` argument.
        for key in ["Top left", "Top center", "Top right", "Middle left", "Center", "Middle right",
                    "Bottom left", "Bottom center", "Bottom right", "Selected",
                    "Exposure", "Contrast", "Temperature", "Saturation", "Luminance", "Vibrance", "Clarity", "Dehaze",
                    "Texture", "Size", "Opacity", "Distance", "Angle", "Blur", "Gamma", "Reds", "Blues",
                    "Input black", "Output white", "Width", "Height", "Expand", "Contract",
                    "Whites", "Blacks", "Highlights", "Shadows", "Masking", "Midpoint", "Roundness",
                    // 1.5.10: the align panel's icons compose their titles from enum rawValues at each call.
                    "Sharpen", "Align", "Distribute", "Left Edges", "Right Edges", "Top Edges", "Bottom Edges",
                    "Horizontal Centers", "Vertical Centers", "Horizontal Spacing", "Vertical Spacing",
                    "Custom…", "Custom ratio",
                    // 1.6.x: Volumetric Light and Rim Light, Reduce Noise, the selection icons, the delete footer
                    // button, GIF play/pause and the levels eyedropper's sample points.
                    "Haze", "Intensity", "Shafts", "Keep Subject Clear", "Depth Contrast", "Fringe", "Choke",
                    "Add Light", "Remove this light", "Extract Depth", "Distances", "Preserve Details",
                    "Color Noise", "Expand Selection", "Feather Selection", "Align left", "Align right",
                    "black", "gray", "white", "Pause", "Play", "Delete layer mask", "New filter layer",
                    // 1.8.x: the Settings window, video layers, the second depth filter, dialog and panel titles.
                    "Settings", "General", "Updates", "Appearance", "Allow MCP control", "Release Notes",
                    "Check for updates automatically", "Grab Frame", "Movie playhead", "Frame delay", "Mute movie",
                    "Zoom in", "Zoom out", "width", "height", "Instagram Portrait", "YouTube Thumb", "Aquas",
                    "Oranges", "Purples", "Export As", "Canvas Size", "Image Size", "Trim", "Open Project",
                    "Save Project As", "Layer Mask", "CMYK Proof Colors", "Search Layers", "Search Fonts",
                    "Stop viewing the mask", "Other formats: TIFF, PDF and GIF",
                    // 1.9.x: the Pen/Pencil/Airbrush kinds, the Fill effect, WebP export and the wider PSD import.
                    "Pen", "Pencil", "Airbrush", "Fill",
                    "Other formats: WebP for the web, TIFF, PDF and GIF",
                    "At 100%, WebP is lossless: every pixel is kept, as in a PNG.",
                    "WebP images can be up to 16,383 pixels on a side. Export a smaller size.",
                    "Only RGB and CMYK Photoshop files can be imported.",
                    "Only 8-bit and 16-bit Photoshop files can be imported.",
                    // 2.x: Warp, Retro Print, Pixelate, perspective crop, Camera Raw presets, movie export, filters page.
                    "Warp", "Reset Warp", "Undo Last", "Distress", "Ink", "Dot Size", "Color Separation",
                    "Exclude Areas…", "Clear Exclusions", "Presets", "No presets yet", "Rename", "Delete",
                    "Filters", "Shortcuts", "None", "Medium", "High", "Low",
                    "Save these settings as a preset", "New preset name", "Hidden filters are still available in Search Commands.",
                    // 2.3: the Light brush's names, the direct-save prompts, an alert's buttons, and the titles a
                    // panel or window is handed as a plain String.
                    "Dodge", "Burn", "Neutral", "Overwrite", "Replace", "Revert", "Keep Mine", "Don’t Save",
                    "Allow", "Don’t Allow", "Export", "What’s new", "Install Update", "Install and Relaunch",
                    "Remind Me Later", "Skip This Version", "Save edits to original images", "JPEG quality",
                    "Color Picker (Text Color)", "Color Picker (Fill Color)", "Color Picker (Stroke Color)",
                    "Color Picker (Background Color)", "Color Picker (Foreground Color)",
                    "Dark Color", "Light Color", "Vignette Color", "Volumetric Light Color",
                    "Point Sample", "3 by 3 Average", "5 by 5 Average", "Bake and Delete", "Remove Links and Delete",
                    "Airbrush has adjustable softness. Pen lays smooth, tapered ink. Pencil builds up graphite. Light dodges and burns in color.",
                    "Saving will replace the original image. To keep both, cancel and choose File › Save As.",
                    "The original has changed or is no longer available. Use Save As to keep your edits in a separate project.",
                    "The original image’s format could not be preserved. Use Save As to keep your edits in a project.",
                    "Perspective Crop can’t resample an animated GIF layer. Crop it with the frame instead.",
                    "MOV export supports up to 8,192 pixels per side. Export a smaller size.",
                    "Another app changed this project. You can revert to the version on disk, losing your unsaved changes, or keep what you have.",
                    // Enum rawValues, which reach the lookup as a variable no literal-level scan can see: the Filter
                    // menu, the blend-mode pop-up, the unit and dither pickers, the guide styles, the tool tips.
                    "Volumetric Light", "Rim Light", "Reduce Noise", "Pixelate", "Retro Print",
                    "Normal", "Darken", "Multiply", "Color Burn", "Linear Burn", "Lighten", "Screen", "Color Dodge",
                    "Linear Dodge (Add)", "Overlay", "Soft Light", "Hard Light", "Vivid Light", "Linear Light",
                    "Pin Light", "Hard Mix", "Difference", "Exclusion", "Divide", "Luminosity",
                    "Percent", "Inches", "Centimeters", "Millimeters", "Global", "Point", "Point Color",
                    "Halftone Dots", "Halftone Lines", "Halftone Diamonds", "Mac Patterns", "Atkinson (Classic Mac)",
                    "Lines", "Dashed Lines", "Light Gray", "Light Blue", "Light Red", "Medium Blue", "Yellow",
                    "Magenta", "Cyan", "Gray", "Color + neutral midtones", "Channel Pack",
                    "Type (T)", "Marquee (M)", "Lasso (L)", "Crop (C)", "Hand (H)", "Zoom (Z)",
                    "Brush (B) · Eraser (E)", "Magic (W) · Tab switches Wand and Object",
                    "Spot Healing Brush (J)", "Clone Stamp (S) · Option-click sets the source", "Smear (R)",
                    // Panels that show a String they were handed: the settings columns, the shortcut recorder's
                    // warnings, a movie's refusal, and the PSD conversion report.
                    "Filter & Adjustment Layer", "Filter Only", "Choose a single key with optional modifiers.",
                    "Text-editing shortcuts need Command, Option, or Control so they do not replace normal typing.",
                    "Movie unavailable. Right-click the timeline to relink and play.",
                    "The copied GIFs exceed this project’s animation memory limit.",
                    "1 more tab", "1 frame · Still canvas", "Scale", "Some dropped items couldn’t be read. Drag JPEG, PNG, GIF, HEIC, HEIF, TIFF, WebP, PDF, or Photoshop (PSD) files from Finder.",
                    // What the app says when it refuses to paint, when a PSD needed converting, and when an MCP
                    // client is being wired up — all handed to a view as a finished String.
                    "Several layers are selected. Select just one to paint on it.",
                    "Nothing is selected, so there’s nowhere to paint. Choose Select › Deselect (⌘D) to paint anywhere.",
                    "Option-click where Clone Stamp should copy from first.",
                    "The layer mask is turned off. Shift-click its thumbnail to turn it on, then paint.",
                    "The smart object was rasterized. Linked contents can’t be edited.",
                    "Layer effects were discarded, so the appearance may differ.",
                    "Editable Photoshop text becomes pixels and can’t be retyped.",
                    "Cropped to the canvas so the file fits in memory. Pixels outside the canvas weren't imported.",
                    "Connected. Ask ChatGPT in a new chat.", "Click Install in Claude to finish.",
                    "Installed version", "Paste into Terminal.", "Show mask alone"] {
            #expect(localizedString(key) != key, "\(key) is still English")
        }
        #expect(localized("Align %@", localizedString("Left Edges")) != "Align Left Edges")
        #expect(localized("Distribute %@ (three or more layers)", localizedString("Vertical Spacing")).contains(localizedString("Vertical Spacing")))
        // Sites that used to build a LocalizedStringKey by interpolation, whose generated key no one can name
        // headlessly: now explicit keys, with the argument landing where the sentence expects it.
        #expect(localized("Original %@ histogram", localizedString("Red")).contains(localizedString("Red")))
        #expect(localized("Light %@", 2).contains("2"))
        #expect(localized("Enter a whole number from 1 to %@ px.", 500).contains("500"))
        #expect(localized(" · Feather %@ px", 5).contains("5"))
        #expect(localized("Frame %@ of %@", 3, 12).contains("3") && localized("Frame %@ of %@", 3, 12).contains("12"))
        #expect(localized("In %@   Out %@", 10, 240).contains("240"))
        #expect(localized("Close %@", "Untitled").contains("Untitled"))
        // Upstream's new menu-state check compares against this title, so the lookup has to be the same one.
        #expect(localizedString("Add Mask") != "Add Mask")
        // 2.x composed strings: the warp hint, preset row labels, the movie-size estimate and the filters note.
        #expect(localized("Delete “%@”?", "Look 1").contains("Look 1"))
        #expect(localized("Rename %@", "Look 1").contains("Look 1"))
        #expect(localized("Show %@ in menus", localizedString("Gaussian Blur")).contains(localizedString("Gaussian Blur")))
        #expect(localized("About %@", "12 MB").contains("12 MB"))
        #expect(localized("Hidden filters are still available in Search Commands (%@).", "⌘F").contains("⌘F"))
        #expect(localized("Clipping mask based on %@. Option-click the bottom of its row to release.", "BG").contains("BG"))
        // 2.3's composed lines. `nameLimit` is an `Int` handed to `%@`, the crash this file remembers.
        #expect(localized("Color Picker (%@)", localizedString("Dark Color")).contains(localizedString("Dark Color")))
        #expect(localized("Save changes to %@?", "poster.png").contains("poster.png"))
        #expect(localized("Overwrite “%@”?", "poster.jpg").contains("poster.jpg"))
        #expect(localized("“%@” was changed on disk.", "photo.png").contains("photo.png"))
        #expect(localized("A preset needs a name of 1 to %@ characters.", 64).contains("64"))
        #expect(localized("%@ layers have nothing to export", 3).contains("3"))
        #expect(localized("%@ of these files already exist in “%@”. Replace them?", 2, "out").contains("out"))
        #expect(localized("%@ %@ is ready to install — you have %@.", "Compositor", "2.3.1", "2.2.1").contains("2.3.1"))
        #expect(localized("%@ · D black and white · X swap · [ ] size · Shift-[ ] hardness · 1–0 opacity · Escape cancel",
                         localizedString("Dodge")).contains(localizedString("Dodge")))
        #expect(localized("There's already a preset called “%@”.", "Look 1").contains("Look 1"))
        #expect(localized("This project uses format version %@. This app supports versions 1–%@.", 99, 28).contains("99"))
        #expect(localized("%@ more tabs", 3).contains("3"))
        #expect(localized("%@ × %@ in at %@ DPI", "8.5", "11", 300).contains("300"))
        #expect(localized("%@ · %@ s", localized("%@ frames", 2), "4.2").contains("4.2"))
        #expect(localized("%@ and %@ more", "“BG”", 2).contains("BG"))
        #expect(localized("“%@” is hidden, or inside a hidden folder. Show it to paint on it.", "BG").contains("BG"))
        #expect(localized("That text box exceeds the %@-pixel or %@-megapixel limit.", 30_000, 100).contains("30000"))
        #expect(localized("Blend mode “%@” isn’t supported and will be applied as Normal.", "CCBurn").contains("CCBurn"))
        #expect(localized("%@ is assigned to both %@ and %@.", "⌘Q", localizedString("Cancel"), localizedString("Replace"))
                .contains("⌘Q"))
        // The escaped percent has to survive as a percent, which is the bug this file exists to remember.
        let zoom = localized("Zoom in (⌘+), now %@. At 100%% each pixel of the export is one pixel of the screen", 100)
        #expect(zoom.contains("100%"), "escaped percent came back as: \(zoom)")
    }

    /// Laid out in a hosting view the way the sheet is: the body runs, so a line that crashes, crashes here.
    private func render(_ root: some View, _ what: String) {
        let view = NSHostingView(rootView: root)
        view.frame = CGRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        #expect(view.bounds.width > 1 && view.bounds.height > 1, "\(what) laid out nothing")
    }

    private func session() throws -> EditorSession {
        let session = EditorSession()
        session.createDocument(width: 40, height: 30)
        let image = try #require(CGImage(width: 40, height: 30, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 40 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: CGDataProvider(data: Data(repeating: 200, count: 40 * 30 * 4) as CFData)!,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        session.insert(ImportedImage(image: image, thumbnail: image, name: "Flat"))
        return session
    }

    @Test func canvasSizeSheetLaysOut() throws {
        let session = try session()
        render(CanvasSizeSheet(document: try #require(session.document), session: session) { _ in }, "Canvas Size")
    }

    @Test func imageSizeSheetLaysOut() throws {
        let session = try session()
        render(ImageSizeSheet(document: try #require(session.document)) { _ in }, "Image Size")
    }

    @Test func newCanvasSheetLaysOut() throws {
        render(NewCanvasSheet(session: try session()), "New Canvas")
    }

    @Test func exportAsSheetLaysOutInEveryFormat() async throws {
        let session = try session()
        let snapshot = try #require(session.projectSnapshot())
        let raster = try await ImageExporter.shared.render(snapshot)
        for format in ExportFormat.allCases {
            // GIF and Channel Pack read the document's layers, EXR needs half floats: the sheet lists only what it has,
            // so each one is opened to reach the lines the others don't draw.
            render(ExportAsSheet(raster: raster, snapshot: snapshot, session: session, format: format) { _ in },
                   "Export As (\(format.rawValue))")
        }
    }

    @Test func filterSheetsLayOut() throws {
        let session = try session()
        // Volumetric Light fetches its depth model the first time it opens; the panel is what's under test here, and
        // a test suite has no business reaching for the network. As in VolumetricLightTests, the source is pointed
        // somewhere local that isn't there.
        let modelSource = DepthModel.source
        DepthModel.source = URL(fileURLWithPath: "/private/tmp/compositor-localization-no-model/", isDirectory: true)
        defer { DepthModel.source = modelSource }
        for kind in FilterKind.allCases {
            session.beginFilter(kind)
            render(FilterSheet(session: session), "Filter (\(kind.rawValue))")
            session.cancelFilter()
        }
    }

    @Test func effectSheetsLayOut() throws {
        let session = try session()
        for kind in LayerEffectKind.allCases {
            render(EffectsSheet(session: session, kind: kind), "Layer Effect (\(kind.rawValue))")
        }
    }

    @Test func brushControlsLayOutWithEveryTip() throws {
        // The Light tip's help lines are composed per tool state and handed to `.help` as a plain String.
        let session = try session()
        session.selectTool(.brush)
        for kind in BrushKind.allCases {
            session.brushKind = kind
            render(BrushControls(session: session), "Brush controls (\(kind.rawValue))")
        }
    }

    @Test func settingsWindowLaysOut() throws {
        // The Settings window is new in 1.8.0 and mostly AppKit-free; the updater is only held, never started.
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
        render(CompositorSettingsView(updater: updater), "Settings")
    }

    @Test func adjustmentSheetsLayOut() throws {
        let session = try session()
        session.beginLevels()
        render(LevelsSheet(session: session), "Levels")
        session.cancelLevels()
        session.beginHueSaturation()
        render(HueSaturationSheet(session: session), "Hue/Saturation")
        session.cancelHueSaturation()
    }
}
