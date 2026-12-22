import ComponentKit
import SwiftUI

/// Where passwords and keys are saved, by the name the user knows: the Keychain on Apple's platforms, this device
/// elsewhere (the Android Keystore, the desktop's keyring and Windows' own protection keep them there).
@MainActor
enum PasswordWording {
  static var savePassword: LocalizedStringKey {
    #if canImport(Darwin)
      "Save password in the Keychain"
    #else
      "Save password on this \(KitDevice.nameInSentence)"
    #endif
  }

  static var keysFooter: LocalizedStringKey {
    #if canImport(Darwin)
      "Keys are stored in your Keychain. Give the public key to the SSH server's administrator, or add it to ~/.ssh/authorized_keys yourself."
    #else
      "Keys are stored on this \(KitDevice.nameInSentence), encrypted. Give the public key to the SSH server's administrator, or add it to ~/.ssh/authorized_keys yourself."
    #endif
  }

  static func passphrase(for file: String) -> LocalizedStringKey {
    #if canImport(Darwin)
      "\(file) is protected by a passphrase. Once it's open, the key is kept in your Keychain without the passphrase, so you won't be asked again."
    #else
      "\(file) is protected by a passphrase. Once it's open, the key is kept on this \(KitDevice.nameInSentence) without the passphrase, so you won't be asked again."
    #endif
  }
}
