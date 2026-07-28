import XCTest

@testable import NoDozeCore

/// The authenticity policy. The digest check proves the bytes are what the release
/// advertised; only these rules can say the release came from the maintainer.
final class UpdateSignatureTests: XCTestCase {

    private let key = Data(repeating: 7, count: 32).base64EncodedString()
    private let signature = Data(repeating: 9, count: 64).base64EncodedString()

    private func alwaysValid(_ signature: Data, _ key: Data) -> Bool { true }
    private func neverValid(_ signature: Data, _ key: Data) -> Bool { false }

    // MARK: - Enforcement

    func testNoPublicKeyMeansNotEnforced() {
        XCTAssertEqual(UpdateSignature.requirement(publicKeyBase64: ""), .notEnforced)
    }

    func testAPublicKeyMeansRequired() {
        XCTAssertEqual(UpdateSignature.requirement(publicKeyBase64: key), .required)
    }

    /// Signing is ACTIVE as of v0.5.0: a key is compiled in, so this build refuses
    /// any update it cannot verify. If this test ever fails, someone has emptied the
    /// trusted key — which would silently downgrade every future update to
    /// digest-only, so it must not happen by accident.
    func testThisBuildEnforcesSignatures() {
        XCTAssertEqual(UpdateSignature.requirement(), .required)
        XCTAssertFalse(UpdateSignature.trustedPublicKeyBase64.isEmpty)
    }

    /// The compiled-in key must be something CryptoKit can actually use — a typo
    /// here would make every update fail verification after release.
    func testTheCompiledInKeyIsAWellFormedEd25519PublicKey() {
        let decoded = Data(base64Encoded: UpdateSignature.trustedPublicKeyBase64)
        XCTAssertEqual(decoded?.count, 32, "an Ed25519 public key is 32 raw bytes")
    }

    // MARK: - Verdicts

    func testWithoutAKeyNothingIsChecked() {
        let verdict = UpdateSignature.verdict(publicKeyBase64: "", signatureBase64: nil, isValid: neverValid)
        XCTAssertEqual(verdict, .skipped)
    }

    func testAValidSignaturePasses() {
        let verdict = UpdateSignature.verdict(publicKeyBase64: key, signatureBase64: signature, isValid: alwaysValid)
        XCTAssertEqual(verdict, .valid)
    }

    func testAnInvalidSignatureIsRejected() {
        let verdict = UpdateSignature.verdict(publicKeyBase64: key, signatureBase64: signature, isValid: neverValid)
        XCTAssertEqual(verdict, .invalidSignature)
    }

    /// The case that matters most: an enforcing build must not treat "the release
    /// carried no signature" as permission to install.
    func testAnEnforcingBuildRejectsAMissingSignature() {
        XCTAssertEqual(
            UpdateSignature.verdict(publicKeyBase64: key, signatureBase64: nil, isValid: alwaysValid),
            .missingSignature
        )
        XCTAssertEqual(
            UpdateSignature.verdict(publicKeyBase64: key, signatureBase64: "", isValid: alwaysValid),
            .missingSignature
        )
    }

    func testAMalformedSignatureIsRejectedRatherThanPassedToTheVerifier() {
        for bad in ["not base64!!", Data(repeating: 1, count: 63).base64EncodedString()] {
            XCTAssertEqual(
                UpdateSignature.verdict(publicKeyBase64: key, signatureBase64: bad, isValid: alwaysValid),
                .malformedSignature,
                "should have rejected: \(bad)"
            )
        }
    }

    func testAMalformedPublicKeyIsRejected() {
        for bad in ["!!!!", Data(repeating: 1, count: 31).base64EncodedString()] {
            XCTAssertEqual(
                UpdateSignature.verdict(publicKeyBase64: bad, signatureBase64: signature, isValid: alwaysValid),
                .malformedPublicKey,
                "should have rejected: \(bad)"
            )
        }
    }

    /// A whitespace-only field is not `isEmpty`, so it counts as "a key is
    /// configured" and reaches the decoder. It must fail there, not sail through.
    func testAWhitespaceOnlyKeyOrSignatureIsRejected() {
        XCTAssertEqual(UpdateSignature.requirement(publicKeyBase64: "   "), .required)
        XCTAssertEqual(
            UpdateSignature.verdict(publicKeyBase64: "   ", signatureBase64: signature, isValid: alwaysValid),
            .malformedPublicKey
        )
        XCTAssertEqual(
            UpdateSignature.verdict(publicKeyBase64: key, signatureBase64: "   ", isValid: alwaysValid),
            .malformedSignature
        )
    }

    func testSurroundingWhitespaceIsTolerated() {
        let verdict = UpdateSignature.verdict(
            publicKeyBase64: "  \(key)\n",
            signatureBase64: "\n\(signature)  ",
            isValid: alwaysValid
        )
        XCTAssertEqual(verdict, .valid)
    }

    // MARK: - What gets signed

    func testTheSignedMessageIsTheLowercasedHexDigest() {
        let hex = String(repeating: "AB", count: 32)
        XCTAssertEqual(UpdateSignature.signedMessage(forSHA256Hex: hex), Data(hex.lowercased().utf8))
    }

    /// The verifier is handed the signature and key it was given, in that order.
    func testTheVerifierReceivesTheDecodedBytes() {
        var seenSignature: Data?
        var seenKey: Data?
        _ = UpdateSignature.verdict(publicKeyBase64: key, signatureBase64: signature) { sig, pub in
            seenSignature = sig
            seenKey = pub
            return true
        }
        XCTAssertEqual(seenSignature?.count, 64)
        XCTAssertEqual(seenKey?.count, 32)
        XCTAssertEqual(seenKey, Data(repeating: 7, count: 32))
    }

    // MARK: - The throwing form the installer actually calls

    func testRequirePassesForAValidSignature() {
        XCTAssertNoThrow(
            try UpdateSignature.require(publicKeyBase64: key, signatureBase64: signature, isValid: alwaysValid)
        )
    }

    /// A build with no key must install on the digest alone, not throw.
    func testRequirePassesWhenNotEnforced() {
        XCTAssertNoThrow(
            try UpdateSignature.require(publicKeyBase64: "", signatureBase64: nil, isValid: neverValid)
        )
    }

    func testRequireThrowsTheVerdictItRejectedOn() {
        let cases: [(String, String?, (Data, Data) -> Bool, UpdateSignature.Verdict)] = [
            (key, signature, neverValid, .invalidSignature),
            (key, nil, alwaysValid, .missingSignature),
            (key, "not base64!!", alwaysValid, .malformedSignature),
            ("!!!!", signature, alwaysValid, .malformedPublicKey),
        ]
        for (publicKey, sig, verifier, expected) in cases {
            XCTAssertThrowsError(
                try UpdateSignature.require(publicKeyBase64: publicKey, signatureBase64: sig, isValid: verifier)
            ) { error in
                XCTAssertEqual(error as? UpdateSignature.Verdict, expected)
            }
        }
    }
}
