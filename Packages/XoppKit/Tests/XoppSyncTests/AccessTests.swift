import XCTest
@testable import XoppSync

final class AccessTests: XCTestCase {
    private let person = AccessIdentity(userId: "USER-1", email: "Ada@School.edu")

    func testSignedOutIsLocal() {
        XCTAssertEqual(resolveAccess(configured: true, identity: nil, probe: nil), .local(configured: true))
        XCTAssertEqual(resolveAccess(configured: false, identity: nil, probe: nil), .local(configured: false))
        XCTAssertEqual(
            resolveAccess(configured: true, identity: AccessIdentity(userId: "", email: "a@b.c"), probe: nil),
            .local(configured: true)
        )
    }

    func testEmailIsLowercasedAndRoleGrantsMembership() {
        let state = resolveAccess(configured: true, identity: person, probe: .role("student"))
        XCTAssertEqual(state, .member(userId: "USER-1", email: "ada@school.edu", role: "student"))
        XCTAssertEqual(accessSurface(state), .localLibrary)
    }

    func testEmptyRoleIsDenied() {
        XCTAssertEqual(
            resolveAccess(configured: true, identity: person, probe: .role(nil)),
            .denied(email: "ada@school.edu")
        )
        XCTAssertEqual(
            resolveAccess(configured: true, identity: person, probe: .role("")),
            .denied(email: "ada@school.edu")
        )
        XCTAssertEqual(accessSurface(.denied(email: "ada@school.edu")), .denied)
    }

    func testRPCFailureIsUnavailable() {
        let state = resolveAccess(configured: true, identity: person, probe: .failed("permission denied"))
        XCTAssertEqual(state, .unavailable(email: "ada@school.edu", message: "permission denied"))
        XCTAssertEqual(accessSurface(state), .localLibrary)
    }

    func testOfflineBecomesUnavailableAndStaysOnTheLocalLibrary() {
        let state = launchAccess(configured: true, identity: person, online: false)
        XCTAssertEqual(state, .unavailable(email: "ada@school.edu", message: accessOfflineMessage))
        XCTAssertEqual(accessSurface(state), .localLibrary)
        XCTAssertFalse(accessShowsSignIn(state))
        XCTAssertNotEqual(accessSurface(state), .checking)
    }

    func testOnlineWithASessionChecksBeforeTheRPC() {
        let state = launchAccess(configured: true, identity: person, online: true)
        XCTAssertEqual(state, .checking)
        XCTAssertEqual(accessSurface(state), .checking)
    }

    func testUnconfiguredNeverChecks() {
        let state = launchAccess(configured: false, identity: person, online: false)
        XCTAssertEqual(state, .local(configured: false))
        XCTAssertEqual(accessSurface(state), .localLibrary)
        XCTAssertFalse(accessShowsSignIn(state))
        XCTAssertTrue(accessShowsSignIn(.local(configured: true)))
    }

    func testBlankFailureMessage() {
        let state = resolveAccess(configured: true, identity: person, probe: .failed("  "))
        XCTAssertEqual(state, .unavailable(email: "ada@school.edu", message: "Couldn't check access."))
    }
}
