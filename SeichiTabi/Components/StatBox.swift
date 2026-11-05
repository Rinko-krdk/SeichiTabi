//
//  StatBox.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//
import SwiftUI

// MARK: - Subviews
struct StatBox: View {
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let count: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundColor(color)
                Spacer()
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Text(count)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
        }
        .padding(16)
        .background(Color(colorScheme == .dark ? .secondarySystemGroupedBackground : .systemBackground))
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(0.02), radius: 6, x: 0, y: 3)
    }
}
