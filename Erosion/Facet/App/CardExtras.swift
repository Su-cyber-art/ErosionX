// SPDX-License-Identifier: GPL-3.0-only
//
//  CardExtras.swift
//  Built-in card design gallery, text overlay rendering, bulk apply
//  helpers and named skin packs. Designs are drawn in code at
//  1536x969 so no large image assets are bundled.
//

import SwiftUI
import UIKit

// MARK: - Text overlay

nonisolated enum TextOverlayPosition: String, CaseIterable, Identifiable {
    case top = "Top"
    case centre = "Centre"
    case bottom = "Bottom"
    var id: String { rawValue }
}

nonisolated enum CardTextOverlay {
    /// Draws `text` over a rendered 1536x969 card PNG and returns new PNG data.
    static func applyingText(to pngData: Data, text: String, fontSize: CGFloat,
                             color: UIColor, position: TextOverlayPosition) -> Data? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let base = UIImage(data: pngData) else { return pngData }
        let size = Skins.cardSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            base.draw(in: CGRect(origin: .zero, size: size))
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byWordWrapping
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.45)
            shadow.shadowOffset = CGSize(width: 0, height: 4)
            shadow.shadowBlurRadius = 8
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
                .foregroundColor: color,
                .paragraphStyle: paragraph,
                .shadow: shadow,
            ]
            let inset: CGFloat = 90
            let maxRect = CGRect(x: inset, y: 0, width: size.width - inset * 2, height: size.height)
            let textHeight = (trimmed as NSString).boundingRect(
                with: CGSize(width: maxRect.width, height: size.height),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs, context: nil).height
            let y: CGFloat
            switch position {
            case .top: y = 70
            case .centre: y = (size.height - textHeight) / 2
            case .bottom: y = size.height - textHeight - 70
            }
            (trimmed as NSString).draw(
                in: CGRect(x: maxRect.minX, y: y, width: maxRect.width, height: textHeight + 8),
                withAttributes: attrs)
        }
        return image.pngData()
    }
}

// MARK: - Built-in designs (drawn in code)


nonisolated enum CardDesignCategory: String, CaseIterable, Identifiable {
    case funny = "Funny"
    case darkHumour = "Dark Humour"
    case brokeMoney = "Broke / Money"
    case clean = "Clean / Minimal"
    case dark = "Dark"
    case colourful = "Colourful / Gradient"
    var id: String { rawValue }
}

nonisolated struct CardDesign: Identifiable {
    let id: String
    let name: String
    let headline: String
    let subline: String
    let topColor: UIColor
    let bottomColor: UIColor
    let textColor: UIColor
    let accentColor: UIColor
    let category: CardDesignCategory

    func render() -> UIImage {
        let size = Skins.cardSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let colors = [topColor.cgColor, bottomColor.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero,
                                      end: CGPoint(x: size.width, y: size.height), options: [])
            }
            // Diagonal accent stripes, kept away from the chip area (left middle).
            cg.saveGState()
            cg.setFillColor(accentColor.withAlphaComponent(0.16).cgColor)
            cg.rotate(by: -.pi / 9)
            for i in 4..<16 {
                cg.fill(CGRect(x: CGFloat(i) * 170, y: -500, width: 62, height: 2200))
            }
            cg.restoreGState()
            // Accent circles top-right / bottom-right.
            cg.setFillColor(accentColor.withAlphaComponent(0.28).cgColor)
            cg.fillEllipse(in: CGRect(x: size.width - 330, y: -150, width: 430, height: 430))
            cg.setFillColor(accentColor.withAlphaComponent(0.18).cgColor)
            cg.fillEllipse(in: CGRect(x: size.width - 230, y: size.height - 230, width: 330, height: 330))

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            let headlineAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 118, weight: .heavy),
                .foregroundColor: textColor,
                .paragraphStyle: paragraph,
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 52, weight: .semibold),
                .foregroundColor: textColor.withAlphaComponent(0.85),
                .paragraphStyle: paragraph,
            ]
            // Headline on the right two-thirds so the chip (left) stays clear.
            let textX: CGFloat = 560
            let textWidth = size.width - textX - 80
            (headline as NSString).draw(
                in: CGRect(x: textX, y: 190, width: textWidth, height: 430),
                withAttributes: headlineAttrs)
            (subline as NSString).draw(
                in: CGRect(x: textX, y: size.height - 230, width: textWidth, height: 160),
                withAttributes: subAttrs)
        }
    }

    func pngData() -> Data? {
        Skins.png(from: render(), size: Skins.cardSize)
    }
}

nonisolated enum CardDesignGallery {
    static let designs: [CardDesign] = [
        CardDesign(id: "broke", name: "Can't Be Broke",
                   headline: "U CAN'T BE BROKE IF U DON'T CHECK UR BANK ACCOUNT",
                   subline: "balance: vibes only",
                   topColor: UIColor(red: 0.98, green: 0.80, blue: 0.10, alpha: 1),
                   bottomColor: UIColor(red: 0.96, green: 0.55, blue: 0.08, alpha: 1),
                   textColor: UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1),
                   accentColor: .white,
                   category: .brokeMoney),
        CardDesign(id: "processing", name: "Processing…",
                   headline: "MY BANK ACCOUNT: PROCESSING…",
                   subline: "savings: 0% · snacks: 100%",
                   topColor: UIColor(red: 0.96, green: 0.93, blue: 0.87, alpha: 1),
                   bottomColor: UIColor(red: 0.90, green: 0.84, blue: 0.74, alpha: 1),
                   textColor: UIColor(red: 0.05, green: 0.10, blue: 0.28, alpha: 1),
                   accentColor: UIColor(red: 0.90, green: 0.20, blue: 0.16, alpha: 1),
                   category: .funny),
        CardDesign(id: "declined", name: "Declined Era",
                   headline: "DECLINED IS MY LOVE LANGUAGE",
                   subline: "try again? absolutely not",
                   topColor: UIColor(red: 0.10, green: 0.02, blue: 0.16, alpha: 1),
                   bottomColor: UIColor(red: 0.38, green: 0.05, blue: 0.42, alpha: 1),
                   textColor: .white,
                   accentColor: UIColor(red: 1.0, green: 0.35, blue: 0.75, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "payday", name: "Payday Millionaire",
                   headline: "PAYDAY MILLIONAIRE (FOR 4 HOURS)",
                   subline: "rich in spirit, poor by Friday",
                   topColor: UIColor(red: 0.02, green: 0.35, blue: 0.22, alpha: 1),
                   bottomColor: UIColor(red: 0.05, green: 0.65, blue: 0.38, alpha: 1),
                   textColor: .white,
                   accentColor: UIColor(red: 1.0, green: 0.85, blue: 0.25, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "midnight", name: "Midnight",
                   headline: "MIDNIGHT",
                   subline: "tap to pay, no questions asked",
                   topColor: UIColor(red: 0.03, green: 0.04, blue: 0.10, alpha: 1),
                   bottomColor: UIColor(red: 0.10, green: 0.14, blue: 0.32, alpha: 1),
                   textColor: .white,
                   accentColor: UIColor(red: 0.45, green: 0.70, blue: 1.0, alpha: 1),
                   category: .dark),
        CardDesign(id: "sunset", name: "Sunset",
                   headline: "GOLDEN HOUR",
                   subline: "spending like it's summer",
                   topColor: UIColor(red: 0.98, green: 0.45, blue: 0.25, alpha: 1),
                   bottomColor: UIColor(red: 0.72, green: 0.16, blue: 0.45, alpha: 1),
                   textColor: .white,
                   accentColor: UIColor(red: 1.0, green: 0.85, blue: 0.40, alpha: 1),
                   category: .colourful),
        CardDesign(id: "mint", name: "Mint Fresh",
                   headline: "FRESH FUNDS",
                   subline: "new card, who dis?",
                   topColor: UIColor(red: 0.55, green: 0.95, blue: 0.82, alpha: 1),
                   bottomColor: UIColor(red: 0.15, green: 0.72, blue: 0.62, alpha: 1),
                   textColor: UIColor(red: 0.02, green: 0.25, blue: 0.22, alpha: 1),
                   accentColor: .white,
                   category: .clean),
        CardDesign(id: "mono", name: "Mono",
                   headline: "LESS, BUT BETTER",
                   subline: "minimal card, maximal taps",
                   topColor: UIColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1),
                   bottomColor: UIColor(red: 0.78, green: 0.78, blue: 0.80, alpha: 1),
                   textColor: UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1),
                   accentColor: UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1),
                   category: .clean),
        CardDesign(id: "tap-pray", name: "Tap and Pray",
                   headline: "TAP AND PRAY",
                   subline: "contactless confidence, zero evidence",
                   topColor: UIColor(red: 0.04, green: 0.12, blue: 0.27, alpha: 1),
                   bottomColor: UIColor(red: 0.05, green: 0.49, blue: 0.48, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.96, green: 0.77, blue: 0.26, alpha: 1),
                   category: .funny),
        CardDesign(id: "main-character", name: "Main Character",
                   headline: "MAIN CHARACTER ENERGY",
                   subline: "budget of a background extra",
                   topColor: UIColor(red: 0.42, green: 0.12, blue: 0.75, alpha: 1),
                   bottomColor: UIColor(red: 1.00, green: 0.18, blue: 0.58, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 1.00, green: 0.88, blue: 0.30, alpha: 1),
                   category: .funny),
        CardDesign(id: "goblin", name: "Professional Goblin",
                   headline: "PROFESSIONAL GOBLIN",
                   subline: "paid in snacks and bad decisions",
                   topColor: UIColor(red: 0.08, green: 0.33, blue: 0.18, alpha: 1),
                   bottomColor: UIColor(red: 0.30, green: 0.49, blue: 0.06, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 0.97, blue: 0.88, alpha: 1),
                   accentColor: UIColor(red: 0.98, green: 0.57, blue: 0.24, alpha: 1),
                   category: .funny),
        CardDesign(id: "no-thoughts", name: "No Thoughts",
                   headline: "NO THOUGHTS, JUST TAP",
                   subline: "brain empty, basket full",
                   topColor: UIColor(red: 0.49, green: 0.83, blue: 0.99, alpha: 1),
                   bottomColor: UIColor(red: 0.77, green: 0.71, blue: 0.99, alpha: 1),
                   textColor: UIColor(red: 0.09, green: 0.15, blue: 0.33, alpha: 1),
                   accentColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   category: .funny),
        CardDesign(id: "menace", name: "Certified Menace",
                   headline: "CERTIFIED MENACE",
                   subline: "small purchases, huge consequences",
                   topColor: UIColor(red: 0.86, green: 0.15, blue: 0.15, alpha: 1),
                   bottomColor: UIColor(red: 0.50, green: 0.11, blue: 0.11, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.99, green: 0.88, blue: 0.28, alpha: 1),
                   category: .funny),
        CardDesign(id: "treat", name: "Treat Yourself",
                   headline: "TREAT YOURSELF (AGAIN)",
                   subline: "future me can deal with it",
                   topColor: UIColor(red: 1.00, green: 0.82, blue: 0.66, alpha: 1),
                   bottomColor: UIColor(red: 1.00, green: 0.50, blue: 0.42, alpha: 1),
                   textColor: UIColor(red: 0.26, green: 0.08, blue: 0.03, alpha: 1),
                   accentColor: UIColor(red: 1.00, green: 0.97, blue: 0.93, alpha: 1),
                   category: .funny),
        CardDesign(id: "mystery", name: "Mystery Shopper",
                   headline: "MYSTERY CHARGE? THAT WAS ME",
                   subline: "£4.99 at 2am, no memory",
                   topColor: UIColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1),
                   bottomColor: UIColor(red: 0.22, green: 0.19, blue: 0.64, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 1),
                   category: .funny),
        CardDesign(id: "cardboard-royalty", name: "Cardboard Royalty",
                   headline: "ROYALTY, BUT MAKE IT BROKE",
                   subline: "crown imaginary, overdraft real",
                   topColor: UIColor(red: 0.35, green: 0.11, blue: 0.53, alpha: 1),
                   bottomColor: UIColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.96, green: 0.77, blue: 0.26, alpha: 1),
                   category: .funny),
        CardDesign(id: "declined-again", name: "Declined Again",
                   headline: "DECLINED AGAIN. SHOCKING.",
                   subline: "the machine knows me too well",
                   topColor: UIColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1),
                   bottomColor: UIColor(red: 0.50, green: 0.11, blue: 0.11, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "jumpscare", name: "Balance Jumpscare",
                   headline: "BALANCE: JUMPSCARE",
                   subline: "open the app if you dare",
                   topColor: UIColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1),
                   bottomColor: UIColor(red: 0.25, green: 0.25, blue: 0.27, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.64, green: 0.90, blue: 0.21, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "debt-fan", name: "Debt Collector Fan Club",
                   headline: "DEBT COLLECTORS LOVE ME",
                   subline: "at least someone calls",
                   topColor: UIColor(red: 0.20, green: 0.25, blue: 0.33, alpha: 1),
                   bottomColor: UIColor(red: 0.01, green: 0.02, blue: 0.09, alpha: 1),
                   textColor: UIColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 1),
                   accentColor: UIColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "flatline", name: "Financial Flatline",
                   headline: "FINANCIALLY FLATLINING",
                   subline: "still tapping, somehow",
                   topColor: UIColor(red: 0.00, green: 0.00, blue: 0.00, alpha: 1),
                   bottomColor: UIColor(red: 0.07, green: 0.31, blue: 0.29, alpha: 1),
                   textColor: UIColor(red: 0.80, green: 0.98, blue: 0.95, alpha: 1),
                   accentColor: UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "overlord", name: "Overdraft Overlord",
                   headline: "OVERDRAFT IS MY OVERLORD",
                   subline: "I work for the bank now",
                   topColor: UIColor(red: 0.23, green: 0.03, blue: 0.39, alpha: 1),
                   bottomColor: UIColor(red: 0.00, green: 0.00, blue: 0.00, alpha: 1),
                   textColor: UIColor(red: 0.93, green: 0.91, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "horror-wallet", name: "Horror Wallet",
                   headline: "MY WALLET IS A HORROR FILM",
                   subline: "every tap is a plot twist",
                   topColor: UIColor(red: 0.00, green: 0.00, blue: 0.00, alpha: 1),
                   bottomColor: UIColor(red: 0.53, green: 0.07, blue: 0.22, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 0.97, blue: 0.93, alpha: 1),
                   accentColor: UIColor(red: 0.86, green: 0.15, blue: 0.15, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "regret", name: "Buy Now, Regret",
                   headline: "BUY NOW, REGRET FOREVER",
                   subline: "interest rates included",
                   topColor: UIColor(red: 0.16, green: 0.15, blue: 0.14, alpha: 1),
                   bottomColor: UIColor(red: 0.60, green: 0.20, blue: 0.07, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 0.93, blue: 0.84, alpha: 1),
                   accentColor: UIColor(red: 0.98, green: 0.57, blue: 0.24, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "statement", name: "Statement Season",
                   headline: "TAP NOW, CRY AT STATEMENT",
                   subline: "emotional damage, itemised",
                   topColor: UIColor(red: 0.09, green: 0.15, blue: 0.33, alpha: 1),
                   bottomColor: UIColor(red: 0.00, green: 0.00, blue: 0.00, alpha: 1),
                   textColor: UIColor(red: 0.86, green: 0.92, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.96, green: 0.45, blue: 0.71, alpha: 1),
                   category: .darkHumour),
        CardDesign(id: "until-friday", name: "Until Friday",
                   headline: "£3.47 UNTIL FRIDAY",
                   subline: "a meal deal is a luxury now",
                   topColor: UIColor(red: 0.92, green: 0.70, blue: 0.03, alpha: 1),
                   bottomColor: UIColor(red: 0.98, green: 0.45, blue: 0.09, alpha: 1),
                   textColor: UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1),
                   accentColor: UIColor(red: 1.00, green: 0.97, blue: 0.93, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "decorative-savings", name: "Decorative Savings",
                   headline: "SAVINGS: PURELY DECORATIVE",
                   subline: "£0.00, but make it aesthetic",
                   topColor: UIColor(red: 0.65, green: 0.77, blue: 0.63, alpha: 1),
                   bottomColor: UIColor(red: 1.00, green: 0.97, blue: 0.88, alpha: 1),
                   textColor: UIColor(red: 0.08, green: 0.33, blue: 0.18, alpha: 1),
                   accentColor: UIColor(red: 0.83, green: 0.69, blue: 0.22, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "payday-vanished", name: "Payday Vanished",
                   headline: "PAYDAY? GONE IN 60 SECONDS",
                   subline: "rent ate first",
                   topColor: UIColor(red: 0.02, green: 0.59, blue: 0.41, alpha: 1),
                   bottomColor: UIColor(red: 0.02, green: 0.31, blue: 0.23, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.96, green: 0.77, blue: 0.26, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "credit-bin", name: "Credit Score Bin",
                   headline: "CREDIT SCORE IN THE BIN",
                   subline: "recycling not available",
                   topColor: UIColor(red: 0.44, green: 0.44, blue: 0.48, alpha: 1),
                   bottomColor: UIColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.64, green: 0.90, blue: 0.21, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "rich-memes", name: "Rich in Memes",
                   headline: "RICH IN MEMES, POOR IN £",
                   subline: "net worth: vibes",
                   topColor: UIColor(red: 0.93, green: 0.28, blue: 0.60, alpha: 1),
                   bottomColor: UIColor(red: 0.49, green: 0.23, blue: 0.93, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "rent-due", name: "Rent Due",
                   headline: "RENT DUE, VIBES OVERDUE",
                   subline: "landlord gets paid, I get character",
                   topColor: UIColor(red: 0.76, green: 0.25, blue: 0.05, alpha: 1),
                   bottomColor: UIColor(red: 0.53, green: 0.07, blue: 0.22, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 0.97, blue: 0.93, alpha: 1),
                   accentColor: UIColor(red: 0.99, green: 0.88, blue: 0.28, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "emergency-vibes", name: "Emergency Vibes",
                   headline: "EMERGENCY FUND: GOOD VIBES",
                   subline: "in case of emergency, panic",
                   topColor: UIColor(red: 0.06, green: 0.46, blue: 0.43, alpha: 1),
                   bottomColor: UIColor(red: 0.09, green: 0.15, blue: 0.33, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.98, green: 0.44, blue: 0.52, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "twelve-dream", name: "Twelve Pounds and a Dream",
                   headline: "£12 AND A DREAM",
                   subline: "dream currently on finance",
                   topColor: UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1),
                   bottomColor: UIColor(red: 0.02, green: 0.71, blue: 0.83, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.99, green: 0.88, blue: 0.28, alpha: 1),
                   category: .brokeMoney),
        CardDesign(id: "arctic", name: "Arctic White",
                   headline: "TAP & GO",
                   subline: "£ · contactless",
                   topColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   bottomColor: UIColor(red: 0.91, green: 0.93, blue: 0.95, alpha: 1),
                   textColor: UIColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1),
                   accentColor: UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 1),
                   category: .clean),
        CardDesign(id: "stone", name: "Stone",
                   headline: "SIMPLE.",
                   subline: "£ everyday spend",
                   topColor: UIColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1),
                   bottomColor: UIColor(red: 0.89, green: 0.85, blue: 0.78, alpha: 1),
                   textColor: UIColor(red: 0.16, green: 0.15, blue: 0.14, alpha: 1),
                   accentColor: UIColor(red: 0.66, green: 0.64, blue: 0.62, alpha: 1),
                   category: .clean),
        CardDesign(id: "skyline", name: "Skyline",
                   headline: "CLEAR SKIES",
                   subline: "£ tap to pay",
                   topColor: UIColor(red: 0.96, green: 0.98, blue: 1.00, alpha: 1),
                   bottomColor: UIColor(red: 0.84, green: 0.92, blue: 0.97, alpha: 1),
                   textColor: UIColor(red: 0.09, green: 0.15, blue: 0.33, alpha: 1),
                   accentColor: UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1),
                   category: .clean),
        CardDesign(id: "blush", name: "Blush",
                   headline: "SOFT TOUCH",
                   subline: "£ contactless",
                   topColor: UIColor(red: 1.00, green: 0.97, blue: 0.97, alpha: 1),
                   bottomColor: UIColor(red: 0.96, green: 0.85, blue: 0.86, alpha: 1),
                   textColor: UIColor(red: 0.31, green: 0.03, blue: 0.14, alpha: 1),
                   accentColor: UIColor(red: 0.96, green: 0.45, blue: 0.71, alpha: 1),
                   category: .clean),
        CardDesign(id: "sand", name: "Sand Dune",
                   headline: "CALM CASH",
                   subline: "£ spend smart",
                   topColor: UIColor(red: 1.00, green: 0.98, blue: 0.93, alpha: 1),
                   bottomColor: UIColor(red: 0.92, green: 0.85, blue: 0.69, alpha: 1),
                   textColor: UIColor(red: 0.26, green: 0.08, blue: 0.03, alpha: 1),
                   accentColor: UIColor(red: 0.83, green: 0.69, blue: 0.22, alpha: 1),
                   category: .clean),
        CardDesign(id: "lilac", name: "Frosted Lilac",
                   headline: "LIGHT & EASY",
                   subline: "£ tap & go",
                   topColor: UIColor(red: 0.98, green: 0.97, blue: 1.00, alpha: 1),
                   bottomColor: UIColor(red: 0.89, green: 0.85, blue: 0.96, alpha: 1),
                   textColor: UIColor(red: 0.23, green: 0.03, blue: 0.39, alpha: 1),
                   accentColor: UIColor(red: 0.65, green: 0.55, blue: 0.98, alpha: 1),
                   category: .clean),
        CardDesign(id: "sage-clean", name: "Sage",
                   headline: "QUIET MONEY",
                   subline: "£ calm and collected",
                   topColor: UIColor(red: 0.94, green: 0.97, blue: 0.93, alpha: 1),
                   bottomColor: UIColor(red: 0.81, green: 0.89, blue: 0.78, alpha: 1),
                   textColor: UIColor(red: 0.10, green: 0.18, blue: 0.10, alpha: 1),
                   accentColor: UIColor(red: 0.40, green: 0.64, blue: 0.05, alpha: 1),
                   category: .clean),
        CardDesign(id: "black-card", name: "Midnight Black",
                   headline: "BLACK CARD",
                   subline: "£ premium",
                   topColor: UIColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 1),
                   bottomColor: UIColor(red: 0.00, green: 0.00, blue: 0.00, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1),
                   category: .dark),
        CardDesign(id: "vault", name: "Navy Vault",
                   headline: "VAULT",
                   subline: "£ secure spend",
                   topColor: UIColor(red: 0.06, green: 0.13, blue: 0.25, alpha: 1),
                   bottomColor: UIColor(red: 0.02, green: 0.04, blue: 0.09, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.23, green: 0.51, blue: 0.96, alpha: 1),
                   category: .dark),
        CardDesign(id: "charcoal-gold", name: "Charcoal Gold",
                   headline: "GOLD STANDARD",
                   subline: "£ · VIP",
                   topColor: UIColor(red: 0.17, green: 0.17, blue: 0.17, alpha: 1),
                   bottomColor: UIColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.83, green: 0.69, blue: 0.22, alpha: 1),
                   category: .dark),
        CardDesign(id: "emerald-night", name: "Emerald Night",
                   headline: "EMERALD",
                   subline: "£ contactless",
                   topColor: UIColor(red: 0.04, green: 0.24, blue: 0.18, alpha: 1),
                   bottomColor: UIColor(red: 0.01, green: 0.10, blue: 0.07, alpha: 1),
                   textColor: UIColor(red: 0.93, green: 0.99, blue: 0.96, alpha: 1),
                   accentColor: UIColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 1),
                   category: .dark),
        CardDesign(id: "noir", name: "Burgundy Noir",
                   headline: "NOIR",
                   subline: "£ evening spend",
                   topColor: UIColor(red: 0.24, green: 0.04, blue: 0.08, alpha: 1),
                   bottomColor: UIColor(red: 0.08, green: 0.01, blue: 0.03, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 0.97, blue: 0.93, alpha: 1),
                   accentColor: UIColor(red: 0.62, green: 0.07, blue: 0.22, alpha: 1),
                   category: .dark),
        CardDesign(id: "carbon", name: "Carbon",
                   headline: "CARBON",
                   subline: "£ tap. done.",
                   topColor: UIColor(red: 0.15, green: 0.16, blue: 0.19, alpha: 1),
                   bottomColor: UIColor(red: 0.05, green: 0.06, blue: 0.07, alpha: 1),
                   textColor: UIColor(red: 0.90, green: 0.91, blue: 0.92, alpha: 1),
                   accentColor: UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 1),
                   category: .dark),
        CardDesign(id: "royal-purple", name: "Royal Purple",
                   headline: "ROYAL",
                   subline: "£ premium plus",
                   topColor: UIColor(red: 0.16, green: 0.08, blue: 0.33, alpha: 1),
                   bottomColor: UIColor(red: 0.05, green: 0.02, blue: 0.13, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.55, green: 0.36, blue: 0.96, alpha: 1),
                   category: .dark),
        CardDesign(id: "ocean", name: "Ocean Wave",
                   headline: "MAKE WAVES",
                   subline: "£ contactless",
                   topColor: UIColor(red: 0.00, green: 0.78, blue: 1.00, alpha: 1),
                   bottomColor: UIColor(red: 0.00, green: 0.45, blue: 1.00, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.40, green: 0.91, blue: 0.98, alpha: 1),
                   category: .colourful),
        CardDesign(id: "bubblegum", name: "Bubblegum",
                   headline: "POP!",
                   subline: "£ fun money",
                   topColor: UIColor(red: 1.00, green: 0.56, blue: 0.67, alpha: 1),
                   bottomColor: UIColor(red: 1.00, green: 0.30, blue: 0.55, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.99, green: 0.88, blue: 0.28, alpha: 1),
                   category: .colourful),
        CardDesign(id: "lime", name: "Lime Punch",
                   headline: "ZESTY",
                   subline: "£ fresh spend",
                   topColor: UIColor(red: 0.83, green: 1.00, blue: 0.25, alpha: 1),
                   bottomColor: UIColor(red: 0.00, green: 0.70, blue: 0.42, alpha: 1),
                   textColor: UIColor(red: 0.02, green: 0.18, blue: 0.09, alpha: 1),
                   accentColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   category: .colourful),
        CardDesign(id: "peach", name: "Peach Sorbet",
                   headline: "SWEET SPEND",
                   subline: "£ tap & go",
                   topColor: UIColor(red: 1.00, green: 0.82, blue: 0.66, alpha: 1),
                   bottomColor: UIColor(red: 1.00, green: 0.55, blue: 0.58, alpha: 1),
                   textColor: UIColor(red: 0.31, green: 0.03, blue: 0.14, alpha: 1),
                   accentColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   category: .colourful),
        CardDesign(id: "violet", name: "Electric Violet",
                   headline: "NEON NIGHTS",
                   subline: "£ · after dark",
                   topColor: UIColor(red: 0.56, green: 0.18, blue: 0.89, alpha: 1),
                   bottomColor: UIColor(red: 1.00, green: 0.00, blue: 0.66, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.99, green: 0.88, blue: 0.28, alpha: 1),
                   category: .colourful),
        CardDesign(id: "tropical", name: "Tropical",
                   headline: "PARADISE",
                   subline: "£ holiday money",
                   topColor: UIColor(red: 0.00, green: 0.90, blue: 0.63, alpha: 1),
                   bottomColor: UIColor(red: 0.00, green: 0.66, blue: 0.91, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.99, green: 0.88, blue: 0.28, alpha: 1),
                   category: .colourful),
        CardDesign(id: "fireworks", name: "Fireworks",
                   headline: "SPARK",
                   subline: "£ light it up",
                   topColor: UIColor(red: 1.00, green: 0.32, blue: 0.18, alpha: 1),
                   bottomColor: UIColor(red: 0.87, green: 0.14, blue: 0.46, alpha: 1),
                   textColor: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
                   accentColor: UIColor(red: 0.98, green: 0.75, blue: 0.14, alpha: 1),
                   category: .colourful),
    ]
}

// MARK: - Skin packs

nonisolated struct SkinPack: Codable, Identifiable {
    var id: String
    var name: String
    var createdAt: TimeInterval
    /// cardID -> base64 PNG (1536x969)
    var artworkByCardID: [String: String]
    /// cardID -> display name at save time
    var cardNames: [String: String]

    var createdDate: Date { Date(timeIntervalSince1970: createdAt) }
}

nonisolated enum SkinPackStore {
    private static var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("CardFace/SkinPacks", isDirectory: true)
    }

    static func loadAll() -> [SkinPack] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        var packs: [SkinPack] = []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let pack = try? JSONDecoder().decode(SkinPack.self, from: data) {
                packs.append(pack)
            }
        }
        return packs.sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    static func save(_ pack: SkinPack) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(pack)
            try data.write(to: directory.appendingPathComponent(pack.id + ".json"), options: .atomic)
            return true
        } catch {
            FacetLog.shared.append("[packs] save failed: \(error.localizedDescription)")
            return false
        }
    }

    static func delete(_ pack: SkinPack) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(pack.id + ".json"))
    }

    /// Snapshot the current artwork of every card into a new pack.
    static func snapshotCurrent(name: String, cards: [WalletCard]) -> SkinPack? {
        var artwork: [String: String] = [:]
        var names: [String: String] = [:]
        for card in cards {
            if let png = CardStore.shared.currentArtworkPNG(for: card) {
                artwork[card.id] = png.base64EncodedString()
                names[card.id] = card.displayName
            }
        }
        guard !artwork.isEmpty else { return nil }
        return SkinPack(id: UUID().uuidString, name: name,
                        createdAt: Date().timeIntervalSince1970,
                        artworkByCardID: artwork, cardNames: names)
    }

    /// A pack that puts one design on every card.
    static func pack(fromDesign design: CardDesign, cards: [WalletCard]) -> SkinPack? {
        guard let png = design.pngData() else { return nil }
        var artwork: [String: String] = [:]
        var names: [String: String] = [:]
        for card in cards {
            artwork[card.id] = png.base64EncodedString()
            names[card.id] = card.displayName
        }
        guard !artwork.isEmpty else { return nil }
        return SkinPack(id: UUID().uuidString, name: design.name,
                        createdAt: Date().timeIntervalSince1970,
                        artworkByCardID: artwork, cardNames: names)
    }
}

// MARK: - Gallery UI

struct CardGalleryView: View {
    /// When set, designs apply to this card; otherwise the user picks
    /// a card (or all cards) after tapping a design.
    var targetCardID: String? = nil

    @EnvironmentObject private var model: AppModel
    @State private var selected: CardDesign?
    @State private var selectedCategory: CardDesignCategory?

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private var visibleDesigns: [CardDesign] {
        guard let selectedCategory else { return CardDesignGallery.designs }
        return CardDesignGallery.designs.filter { $0.category == selectedCategory }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryChip(title: FL("All"), category: nil)
                    ForEach(CardDesignCategory.allCases) { category in
                        categoryChip(title: FL(category.rawValue), category: category)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(visibleDesigns) { design in
                        Button {
                            selected = design
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(uiImage: design.render())
                                    .resizable()
                                    .scaledToFill()
                                    .aspectRatio(1536.0 / 969.0, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                                    )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(design.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(FL(design.category.rawValue))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(FL("Design Gallery"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { design in
            DesignApplySheet(design: design, targetCardID: targetCardID)
                .environmentObject(model)
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
    }

    private func categoryChip(title: String, category: CardDesignCategory?) -> some View {
        let isSelected = selectedCategory == category
        let count = category.map { cat in
            CardDesignGallery.designs.filter { $0.category == cat }.count
        } ?? CardDesignGallery.designs.count
        return Button {
            selectedCategory = category
        } label: {
            Text("\(title) · \(count)")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.15),
                            in: Capsule())
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

private struct DesignApplySheet: View {
    let design: CardDesign
    var targetCardID: String?

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmAll = false
    @State private var savedAsPack = false

    private var targetCard: WalletCard? {
        guard let targetCardID else { return nil }
        return model.cards.first { $0.id == targetCardID }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Image(uiImage: design.render())
                        .resizable()
                        .scaledToFill()
                        .aspectRatio(1536.0 / 969.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if let card = targetCard {
                    Section {
                        Button {
                            if let png = design.pngData() {
                                dismiss()
                                Task { await model.apply(pngData: png, to: card) }
                            }
                        } label: {
                            Label(String(format: FL("Apply to %@"), card.displayName), systemImage: "creditcard")
                        }
                        .disabled(model.busy)
                    }
                } else if !model.cards.isEmpty {
                    Section(FL("Apply to a card")) {
                        ForEach(model.cards) { card in
                            Button {
                                if let png = design.pngData() {
                                    dismiss()
                                    Task { await model.apply(pngData: png, to: card) }
                                }
                            } label: {
                                CardRowContent(card: card)
                            }
                            .disabled(model.busy)
                        }
                    }
                }

                Section {
                    Button {
                        confirmAll = true
                    } label: {
                        Label(String(format: FL("Apply to all %d cards"), model.cards.count), systemImage: "square.stack.3d.up")
                    }
                    .disabled(model.busy || model.cards.isEmpty)
                    .confirmationDialog(
                        String(format: FL("Apply %@ to all %d cards?"), design.name, model.cards.count),
                        isPresented: $confirmAll,
                        titleVisibility: .visible
                    ) {
                        Button(FL("Apply to all cards")) {
                            if let png = design.pngData() {
                                let jobs = model.cards.map { (card: $0, png: png) }
                                dismiss()
                                Task { await model.applyBulk(jobs, title: String(format: FL("Applying %@…"), design.name)) }
                            }
                        }
                        Button(FL("Cancel"), role: .cancel) {}
                    } message: {
                        Text(FL("Each card's current artwork is backed up first."))
                    }

                    Button {
                        if let pack = SkinPackStore.pack(fromDesign: design, cards: model.cards),
                           SkinPackStore.save(pack) {
                            savedAsPack = true
                        }
                    } label: {
                        Label(savedAsPack ? FL("Saved as skin pack") : FL("Save as skin pack"),
                              systemImage: savedAsPack ? "checkmark.circle" : "archivebox")
                    }
                    .disabled(model.cards.isEmpty || savedAsPack)
                } footer: {
                    Text(FL("Applying backs up each card's current artwork first, so you can restore it from the card's backup history."))
                }
            }
            .navigationTitle(design.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(FL("Cancel")) { dismiss() }
                }
            }
        }
    }
}

// MARK: - Skin packs UI

private struct SkinPackApplyButton: View {
    let pack: SkinPack
    let disabled: Bool
    let onConfirm: () -> Void
    @State private var confirm = false

    var body: some View {
        Button(FL("Apply")) {
            confirm = true
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .confirmationDialog(
            String(format: FL("Apply pack %@?"), pack.name),
            isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button(FL("Apply pack"), action: onConfirm)
            Button(FL("Cancel"), role: .cancel) {}
        } message: {
            Text(FL("Cards in the pack get their saved artwork back. Current artwork is backed up first."))
        }
    }
}

struct SkinPacksView: View {
    @EnvironmentObject private var model: AppModel
    @State private var packs: [SkinPack] = []
    @State private var showSavePrompt = false
    @State private var newPackName = ""

    var body: some View {
        List {
            Section {
                Button {
                    newPackName = ""
                    showSavePrompt = true
                } label: {
                    Label(FL("Save current cards as a pack"), systemImage: "plus.circle")
                }
                .disabled(model.busy || model.cards.isEmpty)
            } footer: {
                Text(FL("A pack remembers the artwork on each card right now. Apply it later to put that exact set back."))
            }

            if packs.isEmpty {
                Section {
                    Text(FL("No skin packs yet."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(FL("Packs")) {
                    ForEach(packs) { pack in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.name).font(.body.weight(.medium))
                                Text(String(format: FL("%d card(s)"), pack.artworkByCardID.count) + " · \(pack.createdDate.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            SkinPackApplyButton(pack: pack, disabled: model.busy) {
                                apply(pack)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            SkinPackStore.delete(packs[index])
                        }
                        packs = SkinPackStore.loadAll()
                    }
                }
            }
        }
        .navigationTitle(FL("Skin Packs"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { packs = SkinPackStore.loadAll() }
        .alert(FL("Save skin pack"), isPresented: $showSavePrompt) {
            TextField(FL("Pack name"), text: $newPackName)
            Button(FL("Save")) {
                let name = newPackName.trimmingCharacters(in: .whitespacesAndNewlines)
                let cards = model.cards
                Task {
                    let pack = await Task.detached(priority: .userInitiated) {
                        SkinPackStore.snapshotCurrent(name: name.isEmpty ? FL("My pack") : name, cards: cards)
                    }.value
                    if let pack, SkinPackStore.save(pack) {
                        packs = SkinPackStore.loadAll()
                    } else {
                        model.alertMessage = FL("Could not save the pack — no card artwork could be read.")
                    }
                }
            }
            Button(FL("Cancel"), role: .cancel) {}
        } message: {
            Text(String(format: FL("Saves the current artwork of all %d card(s)."), model.cards.count))
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .background(
            Color.clear.alert(Brand.name, isPresented: Binding(
                get: { model.alertMessage != nil },
                set: { if !$0 { model.alertMessage = nil } }
            )) {
                Button(FL("OK")) { model.alertMessage = nil }
            } message: {
                Text(model.alertMessage ?? "")
            }
        )
    }

    private func apply(_ pack: SkinPack) {
        var jobs: [(card: WalletCard, png: Data)] = []
        for card in model.cards {
            if let base64 = pack.artworkByCardID[card.id],
               let png = Data(base64Encoded: base64) {
                jobs.append((card: card, png: png))
            }
        }
        guard !jobs.isEmpty else {
            model.alertMessage = FL("None of the cards in this pack are in Wallet any more.")
            return
        }
        Task { await model.applyBulk(jobs, title: String(format: FL("Applying %@…"), pack.name)) }
    }
}
