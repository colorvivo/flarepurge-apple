import SwiftUI

enum ViewState<T> {
    case idle
    case loading
    case loaded(T)
    case empty
    case error(Error)
}

struct ViewStateContainer<T, LoadedContent: View, EmptyContent: View>: View {
    let state: ViewState<T>
    let loaded: (T) -> LoadedContent
    let emptyView: EmptyContent
    let onRetry: (() -> Void)?

    init(
        state: ViewState<T>,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder loaded: @escaping (T) -> LoadedContent,
        @ViewBuilder empty: () -> EmptyContent
    ) {
        self.state = state
        self.onRetry = onRetry
        self.loaded = loaded
        self.emptyView = empty()
    }

    var body: some View {
        switch state {
        case .idle:
            Color.clear
        case .loading:
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let value):
            loaded(value)
        case .empty:
            emptyView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let error):
            ErrorStateView(error: error, onRetry: onRetry)
        }
    }
}

struct ErrorStateView: View {
    let error: Error
    let onRetry: (() -> Void)?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 48, height: 48)
                .foregroundStyle(.secondary)
            Text(error.localizedDescription)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if let onRetry {
                Button(action: onRetry) {
                    Text("action.retry", bundle: .main)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
