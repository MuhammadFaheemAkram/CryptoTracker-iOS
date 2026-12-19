//
//  SignInViewModel.swift
//  CryptoTracker
//
//  Phase 7A: sign in, or create an account.
//

import Foundation

@MainActor
@Observable
final class SignInViewModel {
    enum Mode: String, CaseIterable, Identifiable {
        case signIn = "Sign in"
        case signUp = "Create account"
        var id: String { rawValue }
    }

    var mode: Mode = .signIn { didSet { error = nil } }
    var name = ""
    var email = ""
    var password = ""
    private(set) var isWorking = false
    private(set) var error: AppError?

    private let auth: AuthRepository

    init(auth: AuthRepository) {
        self.auth = auth
    }

    /// The server's own rules, checked first so the person isn't sent a round trip to learn them: an email
    /// that looks like one, a password of at least 8 characters, and a name when signing up.
    var canSubmit: Bool {
        guard !isWorking, email.contains("@"), email.contains("."), password.count >= 8 else { return false }
        return mode == .signIn || !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Returns `true` when the sheet should close.
    func submit() async -> Bool {
        guard canSubmit else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            switch mode {
            case .signIn:
                try await auth.login(email: email, password: password)
            case .signUp:
                try await auth.signUp(name: name, email: email, password: password)
            }
            error = nil
            password = "" // never kept longer than needed
            return true
        } catch let appError as AppError {
            error = Self.explain(appError, mode: mode)
            return false
        } catch {
            self.error = .unknown(String(describing: error))
            return false
        }
    }

    /// A 401 at login is "wrong email or password", whatever the server's wording.
    nonisolated static func explain(_ error: AppError, mode: Mode) -> AppError {
        if mode == .signIn, error.httpStatus == 401 {
            return .validation("That email and password don't match an account.")
        }
        return error
    }
}
