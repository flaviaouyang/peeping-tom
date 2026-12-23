import SwiftUI

/// A short value to type. What is typed counts on Return, on leaving the field and on leaving the page.
struct EntryField: View {
    /// Its name, one of a kind on the page.
    let title: String
    /// The value as it reads.
    let text: String
    let model: AppModel
    var hint = ""
    var width: CGFloat = 82
    /// Takes what was typed if it is a value, and returns how the value in force reads.
    let set: (String) -> String
    private let draft: State<String>
    @FocusState private var isFocused: Bool

    /// Creates the field.
    ///
    /// - Parameters:
    ///   - title: Its name, one of a kind on the page.
    ///   - text: The value as it reads.
    ///   - model: The app's model.
    ///   - hint: More about the value, for its tip and VoiceOver.
    ///   - width: How wide it is.
    ///   - set: Takes what was typed if it is a value, and returns how the value in force reads.
    init(
        title: String, text: String, model: AppModel, hint: String = "", width: CGFloat = 82,
        set: @escaping (String) -> String
    ) {
        self.title = title
        self.text = text
        self.model = model
        self.hint = hint
        self.width = width
        self.set = set
        draft = State(initialValue: text)
    }

    var body: some View {
        TextField(title, text: draft.projectedValue)
            .labelsHidden()
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.ink)
            .focused($isFocused)
            .padding(.horizontal, 4)
            .frame(width: width, height: 24)
            .background(Theme.panel, in: .rect(cornerRadius: Theme.controlRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .strokeBorder(Theme.ink, lineWidth: isFocused ? 2 : 1)
            )
            .help(hint)
            .accessibilityHint(hint)
            .onSubmit(commit)
            .onChange(of: isFocused) { _, focused in
                if focused {
                    model.editedField = title
                } else {
                    commit()
                    stopEditing()
                }
            }
            .onChange(of: text) { _, text in draft.wrappedValue = text }
            .onChange(of: model.isOpen) { _, isOpen in if !isOpen { commit() } }
            .onDisappear {
                commit()
                stopEditing()
            }
    }

    private func commit() { draft.wrappedValue = set(draft.wrappedValue) }

    /// Gives Return back to the shortcuts, unless another field has already taken over.
    private func stopEditing() {
        if model.editedField == title { model.editedField = nil }
    }
}
