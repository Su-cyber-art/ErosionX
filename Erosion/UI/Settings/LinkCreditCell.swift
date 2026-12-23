//
//  LinkCreditCell.swift
//  PartyUI
//
//  Created by lunginspector on 3/3/26.
//

import SwiftUI

var creditCell: CGFloat {
    if #available(iOS 19.0, *) { return 14 } else { return 16 }
}

struct LinkCreditCell: View {
    var image: Image? = nil
    var symbol: String = "cube.box.fill"
    var tint: Color = Color.accentColor
    var name: String
    var description: String
    var url: String
    @Environment(\.openURL) var openURL
    
    var body: some View {
        Button {
            if !url.isEmpty, let targetURL = URL(string: url) {
                openURL(targetURL)
            }
        } label: {
            HStack(spacing: creditCell) {
                if let image = image {
                    LinkCreditIcon(image: image)
                } else {
                    ToolIcon(symbol: symbol, tint: tint, size: 38)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name.loc)
                        .font(.subheadline.weight(.semibold))
                    Text(description.loc)
                        .multilineTextAlignment(.leading)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !url.isEmpty {
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 2)
        }
        .foregroundStyle(Color(.label))
    }
}

// icon for credits cell
struct LinkCreditIcon: View {
    var image: Image
    
    var body: some View {
        if #available(iOS 19.0, *) {
            image
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
                .background(Color(.systemGray6))
                .clipShape(.capsule)
                .glassEffect(.regular, in: .capsule)
        } else {
            image
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
                .background(Color(.systemGray6))
                .clipShape(.rect(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                }
        }
    }
}
