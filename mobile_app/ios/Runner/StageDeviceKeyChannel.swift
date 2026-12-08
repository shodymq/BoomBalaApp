// Closed iPhone staging sign-in key. Compiled ONLY when the Runner target's
// Profile-dev configuration defines BB_STAGE_DEVICE_KEY; Debug, Release,
// Profile and the other -dev configurations contain none of this code.
#if BB_STAGE_DEVICE_KEY
import CryptoKit
import Flutter
import Foundation
import Security

/// Non-exportable P-256 key in the Secure Enclave, stored as a
/// WhenUnlockedThisDeviceOnly Keychain item (no backup, no migration).
/// Only its public key and purpose-bound signatures leave this type.
enum StageDeviceKey {
  static let channelName = "kz.boombala/stage_device_key"
  static let bundleIdentifier = "kz.boombala.app.dev"
  private static let tag = Data("kz.boombala.app.dev.stage-device-key.v1".utf8)

  /// Mirrors backend/app/core/security/stage_device.py.
  static let prefix = Data(
    "boombala:private-iphone-staging:sign-in:v1\u{0}mobile-staging.boombala.kz:18443\u{0}".utf8
  )
  static let messageLength = prefix.count + 16 + 32 + 16 + 32
  private static let queue = DispatchQueue(label: "kz.boombala.stage-device-key", qos: .userInitiated)

  enum Failure: Error {
    case absent
    case temporary(OSStatus)
    case unsupported
    case rejectedMessage
    case failed(String)

    var flutterError: FlutterError {
      switch self {
      case .absent:
        return FlutterError(code: "absent", message: "No device key", details: nil)
      case .temporary(let status):
        return FlutterError(code: "temporary", message: "Keychain unavailable (\(status))", details: nil)
      case .unsupported:
        return FlutterError(code: "unsupported", message: "Secure Enclave unavailable", details: nil)
      case .rejectedMessage:
        return FlutterError(code: "rejected_message", message: "Not a sign-in challenge for this key", details: nil)
      case .failed(let reason):
        return FlutterError(code: "failed", message: reason, details: nil)
      }
    }
  }

  static func register(with messenger: FlutterBinaryMessenger) {
    // Belt and braces: the compile-time flag plus the dev bundle identifier.
    guard Bundle.main.bundleIdentifier == bundleIdentifier else { return }
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any]
      // Keychain and Secure Enclave calls can block; keep them off the UI
      // thread. Serial, so two quick taps can never create two keys.
      StageDeviceKey.queue.async {
        let outcome: Any?
        do {
          switch call.method {
          case "publicKey":
            if let key = try StageDeviceKey.existingKey() {
              outcome = FlutterStandardTypedData(bytes: try StageDeviceKey.publicKeyData(of: key))
            } else {
              outcome = nil
            }
          case "createKey":
            let key = try StageDeviceKey.existingKey() ?? StageDeviceKey.createKey()
            outcome = FlutterStandardTypedData(bytes: try StageDeviceKey.publicKeyData(of: key))
          case "sign":
            guard let challengeId = arguments?["challengeId"] as? String,
                  let message = (arguments?["message"] as? FlutterStandardTypedData)?.data
            else { throw Failure.rejectedMessage }
            outcome = FlutterStandardTypedData(
              bytes: try StageDeviceKey.sign(message, challengeId: challengeId)
            )
          default:
            DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
            return
          }
        } catch let failure as Failure {
          DispatchQueue.main.async { result(failure.flutterError) }
          return
        } catch {
          DispatchQueue.main.async { result(Failure.failed("\(error)").flutterError) }
          return
        }
        DispatchQueue.main.async { result(outcome) }
      }
    }
  }

  // MARK: Keychain

  private static func ensureSecureEnclave() throws {
    #if targetEnvironment(simulator)
    throw Failure.unsupported
    #else
    guard SecureEnclave.isAvailable else { throw Failure.unsupported }
    #endif
  }

  /// nil only for errSecItemNotFound; every other non-success is thrown, so
  /// a locked device is never mistaken for a missing key.
  static func existingKey() throws -> SecKey? {
    try ensureSecureEnclave()
    let query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
      kSecAttrApplicationTag as String: tag,
      kSecReturnRef as String: true,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    switch status {
    case errSecSuccess:
      guard let item, CFGetTypeID(item) == SecKeyGetTypeID() else {
        throw Failure.failed("Unexpected Keychain item")
      }
      return (item as! SecKey)  // type checked above
    case errSecItemNotFound:
      return nil
    default:
      throw classify(status)
    }
  }

  private static func createKey() throws -> SecKey {
    try ensureSecureEnclave()
    var cfError: Unmanaged<CFError>?
    guard let access = SecAccessControlCreateWithFlags(
      nil,
      kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      .privateKeyUsage,
      &cfError
    ) else {
      throw Failure.failed("Access control: \(String(describing: cfError?.takeRetainedValue()))")
    }
    let attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeySizeInBits as String: 256,
      kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
      kSecPrivateKeyAttrs as String: [
        kSecAttrIsPermanent as String: true,
        kSecAttrApplicationTag as String: tag,
        kSecAttrAccessControl as String: access,
      ] as [String: Any],
    ]
    guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &cfError) else {
      let error = cfError?.takeRetainedValue()
      if let error, CFErrorGetCode(error) == Int(errSecInteractionNotAllowed) {
        throw Failure.temporary(errSecInteractionNotAllowed)
      }
      throw Failure.failed("Key creation: \(String(describing: error))")
    }
    return key
  }

  private static func classify(_ status: OSStatus) -> Failure {
    switch status {
    case errSecInteractionNotAllowed, errSecNotAvailable, errSecAuthFailed:
      return .temporary(status)
    default:
      return .failed("Keychain status \(status)")
    }
  }

  /// 65-byte uncompressed X9.63 point, the format the server pins.
  static func publicKeyData(of privateKey: SecKey) throws -> Data {
    var cfError: Unmanaged<CFError>?
    guard let publicKey = SecKeyCopyPublicKey(privateKey),
          let data = SecKeyCopyExternalRepresentation(publicKey, &cfError) as Data?,
          data.count == 65, data.first == 0x04
    else { throw Failure.failed("Public key unavailable") }
    return data
  }

  // MARK: Signing

  /// Signs only a closed-staging sign-in challenge for [challengeId] that is
  /// bound to THIS key's fingerprint; never arbitrary bytes.
  static func sign(_ message: Data, challengeId: String) throws -> Data {
    guard let privateKey = try existingKey() else { throw Failure.absent }
    let fingerprint = Data(SHA256.hash(data: try publicKeyData(of: privateKey)))
    guard isSignInChallenge(message, challengeId: challengeId, fingerprint: fingerprint) else {
      throw Failure.rejectedMessage
    }
    var cfError: Unmanaged<CFError>?
    guard let signature = SecKeyCreateSignature(
      privateKey, .ecdsaSignatureMessageX962SHA256, message as CFData, &cfError
    ) as Data? else {
      let error = cfError?.takeRetainedValue()
      if let error, CFErrorGetCode(error) == Int(errSecInteractionNotAllowed) {
        throw Failure.temporary(errSecInteractionNotAllowed)
      }
      throw Failure.failed("Signing: \(String(describing: error))")
    }
    return signature
  }

  static func isSignInChallenge(_ message: Data, challengeId: String, fingerprint: Data) -> Bool {
    guard message.count == messageLength, fingerprint.count == 32,
          let idBytes = challengeIdBytes(challengeId)
    else { return false }
    let bytes = [UInt8](message)
    let head = [UInt8](prefix) + idBytes
    return bytes.starts(with: head) && bytes.suffix(32).elementsEqual(fingerprint)
  }

  /// "sdev_" + 32 lowercase hex characters -> 16 bytes.
  static func challengeIdBytes(_ challengeId: String) -> [UInt8]? {
    guard challengeId.hasPrefix("sdev_") else { return nil }
    let hex = Array(challengeId.dropFirst(5).utf8)
    guard hex.count == 32 else { return nil }
    var out: [UInt8] = []
    out.reserveCapacity(16)
    for i in stride(from: 0, to: 32, by: 2) {
      guard let hi = nibble(hex[i]), let lo = nibble(hex[i + 1]) else { return nil }
      out.append(hi << 4 | lo)
    }
    return out
  }

  private static func nibble(_ c: UInt8) -> UInt8? {
    switch c {
    case UInt8(ascii: "0")...UInt8(ascii: "9"): return c - UInt8(ascii: "0")
    case UInt8(ascii: "a")...UInt8(ascii: "f"): return c - UInt8(ascii: "a") + 10
    default: return nil
    }
  }
}
#endif
