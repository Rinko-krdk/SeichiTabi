//
//  ConfirmDeleteSwipeAction.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/10.
//

import SwiftUI

struct ConfirmDeleteSwipeAction: ViewModifier {
    let title: String
    let message: String
    let deleteAction: () -> Void
    
    @State private var showConfirmation = false
    
    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button {
                    showConfirmation = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .tint(.red)
            }
            .alert(
                title,
                isPresented: $showConfirmation,
            ) {
                Button("Delete", role: .destructive) {
                    deleteAction()
                }
                
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(message)
            }
    }
}

extension View {
    func confirmDeleteSwipeAction(
        title: String,
        message: String,
        deleteAction: @escaping () -> Void
    ) -> some View {
        modifier(
            ConfirmDeleteSwipeAction(
                title: title,
                message: message,
                deleteAction: deleteAction
            )
        )
    }
}
