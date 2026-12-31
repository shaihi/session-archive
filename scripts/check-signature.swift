// Usage: check-signature.swift FILE SIGNATURE PUBLIC-KEY. Fails unless the signature belongs to the file and the key.
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4, let signature = Data(base64Encoded: arguments[2]), let raw = Data(base64Encoded: arguments[3]) else {
    fatalError("Expected a file, a signature and a public key")
}
let key = try Curve25519.Signing.PublicKey(rawRepresentation: raw)
guard key.isValidSignature(signature, for: try Data(contentsOf: URL(filePath: arguments[1]))) else {
    print("The signature does not match the key in the app: \(arguments[1])")
    exit(1)
}
