//
//  SignInView.swift
//  CryptoTracker
//
//  Phase 7A: sign in, or create an account.
//

import SwiftUI

struct SignInView: View {
    @State private var model: SignInViewModel
    private let onFinish: () -> Void

    @FocusState private var focused: Field?
    private enum Field { case name, email, password }

    init(model: SignInViewModel, onFinish: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $model.mode) {
                        ForEach(SignInViewModel.Mode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    if model.mode == .signUp {
                        TextField("Name", text: $model.name)
                            .textContentType(.name)
                            .focused($focused, equals: .name)
                    }
                    TextField("Email", text: $model.email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .email)
                    SecureField("Password", text: $model.password)
                        .textContentType(model.mode == .signUp ? .newPassword : .password)
                        .focused($focused, equals: .password)
                } footer: {
                    Text(model.mode == .signUp
                         ? "At least 8 characters. Your watchlist and portfolio on this phone go to the new account."
                         : "Your watchlist, portfolio, currency and appearance follow you to your other devices.")
                }

                if let error = model.error {
                    Label(error.errorDescription ?? "Couldn't sign in", systemImage: error.symbolName)
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(Theme.Colors.negative)
                        .listRowBackground(Color.clear)
                }

                Section {
                    Button {
                        focused = nil
                        Task {
                            if await model.submit() { onFinish() }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if model.isWorking {
                                ProgressView()
                            } else {
                                Text(model.mode.rawValue).fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(!model.canSubmit)
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { onFinish() }
                }
            }
        }
        .interactiveDismissDisabled(model.isWorking)
    }
}

#Preview("Sign in") {
    let environment = AppEnvironment.preview()
    return SignInView(model: environment.makeSignInViewModel(), onFinish: {})
}
