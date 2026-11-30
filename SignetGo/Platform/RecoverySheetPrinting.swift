import UIKit

/// Upstream's `RecoverySheetPrinter.print` on iOS: the sheet's PDF, made in memory by
/// upstream's `pdfData`, handed to the system print panel. Signet Go writes no file; what the
/// panel does with it (a printer, or a PDF the user asks for) is the user's choice, as on the Mac.
extension RecoverySheetPrinter {
    /// A4, or US Letter where that is the paper in use.
    static var paperSize: CGSize {
        ["US", "CA", "MX", "PH", "CL", "CO", "VE"].contains(Locale.current.region?.identifier ?? "")
            ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
    }

    static func print(_ sheet: RecoverySheet) {
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = "Signet recovery sheet"
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = pdfData(for: sheet, paperSize: paperSize)
        controller.present(animated: true) { controller, _, _ in
            // Drop the PDF (it holds the key) as soon as the panel is done with it.
            controller.printingItem = nil
        }
    }
}
