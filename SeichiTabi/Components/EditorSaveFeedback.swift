import SwiftUI

struct EditorSaveFeedback: View {
    let message: String?
    let retry: () -> Void

    var body: some View {
        if let message {
            HStack(spacing: 12) {
                Text("Couldn't save changes. \(message)")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Retry", action: retry)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.regularMaterial)
        }
    }
}
