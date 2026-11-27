import Foundation

public struct AccessIdentity: Equatable, Sendable {
    public var userId: String
    public var email: String

    public init(userId: String, email: String) {
        self.userId = userId
        self.email = email.lowercased()
    }
}

public enum AccessProbe: Equatable, Sendable {
    /// The device has no network, so the role RPC is not called.
    case offline
    case failed(String)
    case role(String?)
}

public enum AccessState: Equatable, Sendable {
    case local(configured: Bool)
    case checking
    case member(userId: String, email: String, role: String)
    case denied(email: String)
    case unavailable(email: String, message: String)
}

public enum AccessSurface: Equatable, Sendable {
    case localLibrary
    case checking
    case denied
}

public let accessOfflineMessage = "The network is offline."

/// Same decisions as `membership` in `useAccess.ts`.
/// A missing probe with a signed-in, configured account is `checking`.
/// Offline is `unavailable` and is not `checking`.
public func resolveAccess(configured: Bool, identity: AccessIdentity?, probe: AccessProbe?) -> AccessState {
    let email = identity?.email.lowercased() ?? ""
    let userId = identity?.userId ?? ""
    if email.isEmpty || userId.isEmpty {
        return .local(configured: configured)
    }
    if !configured {
        return .local(configured: false)
    }
    guard let probe else {
        return .checking
    }
    switch probe {
    case .offline:
        return .unavailable(email: email, message: accessOfflineMessage)
    case .failed(let message):
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return .unavailable(email: email, message: text.isEmpty ? "Couldn't check access." : text)
    case .role(let role):
        if let role, !role.isEmpty {
            return .member(userId: userId, email: email, role: role)
        }
        return .denied(email: email)
    }
}

/// Keep member, denied, and unavailable on screen while the same account is re-checked.
/// A path change or a token refresh must not swap the root view to "Checking access…".
/// A different email, or a state that is not one of those three, does show the check.
public func nextWhileProbing(current: AccessState, identity: AccessIdentity) -> AccessState {
    let email = identity.email
    switch current {
    case .member(_, let currentEmail, _) where currentEmail == email,
         .denied(let currentEmail) where currentEmail == email,
         .unavailable(let currentEmail, _) where currentEmail == email:
        return current
    default:
        return .checking
    }
}

/// What to show before a role RPC. Offline never returns `checking`.
public func launchAccess(configured: Bool, identity: AccessIdentity?, online: Bool) -> AccessState {
    if configured, identity != nil, !online {
        return resolveAccess(configured: configured, identity: identity, probe: .offline)
    }
    if configured, identity != nil, online {
        return .checking
    }
    return resolveAccess(configured: configured, identity: identity, probe: nil)
}

/// `unavailable` stays on the local library. Airplane mode must not be a spinner.
public func accessSurface(_ state: AccessState) -> AccessSurface {
    switch state {
    case .checking:
        return .checking
    case .denied:
        return .denied
    case .local, .member, .unavailable:
        return .localLibrary
    }
}

public func accessShowsSignIn(_ state: AccessState) -> Bool {
    if case .local(true) = state { return true }
    return false
}

public func accessShowsSignOut(_ state: AccessState) -> Bool {
    switch state {
    case .member, .denied, .unavailable:
        return true
    case .local, .checking:
        return false
    }
}

public func accessUnavailableCopy(email: String) -> String {
    let who = email.isEmpty ? "this account" : email
    return "Couldn't check whether \(who) may use Kallio Notes."
}
