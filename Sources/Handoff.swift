import Foundation
import Security

struct Handoff {
    let link: YouTubeLink
    let play: Bool
    let muted: Bool
    let volume: Int
    let rate: Double

    static let scheme: String = {
        let types = Bundle.main.object(forInfoDictionaryKey:"CFBundleURLTypes") as? [[String:Any]]
        return (types?.first?["CFBundleURLSchemes"] as? [String])?.first ?? "notchplay-dev"
    }()

    // The URL handler receives only one fixed-size ciphertext. Never accept the
    // old plaintext format, or consult Keychain for malformed URLs.
    init?(_ url:URL, scheme:String = Handoff.scheme,
          privateKey: () -> SecKey? = { HandoffKey.lookup(create:false) }) {
        let prefix = scheme + "://play?box="
        let raw = url.absoluteString
        guard raw.utf8.count == prefix.utf8.count + 342, raw.hasPrefix(prefix) else { return nil }
        let box = String(raw.dropFirst(prefix.count))
        guard box.range(of:"^[A-Za-z0-9_-]{342}$",options:.regularExpression) != nil,
              let encrypted = Data(base64Encoded:box.replacingOccurrences(of:"-",with:"+")
                .replacingOccurrences(of:"_",with:"/") + "=="),
              let key = privateKey(),
              let clear = SecKeyCreateDecryptedData(key,.rsaEncryptionOAEPSHA256,encrypted as CFData,nil) as Data?,
              let payload = String(data:clear,encoding:.utf8),
              let c = URLComponents(string:payload), c.scheme == scheme, c.host == "play",
              c.path.isEmpty, c.user == nil, c.password == nil, c.port == nil, c.fragment == nil,
              let fields = c.queryItems, fields.count == 6 else { return nil }
        func field(_ key:String) -> String { fields.first { $0.name == key }?.value ?? "" }
        let id = field("v")
        guard id.utf8.count == 11, id.range(of:"^[a-zA-Z0-9_-]{11}$",options:.regularExpression) != nil,
              let t = Int(field("t")), (0...864000).contains(t),
              let link = YouTubeLink("https://youtu.be/\(id)?t=\(t)"),
              let volume = Int(field("volume")), (0...100).contains(volume),
              let rate = Double(field("rate")), (0.25...4).contains(rate),
              ["0","1"].contains(field("play")), ["0","1"].contains(field("muted")) else { return nil }
        self.link = link
        self.volume = volume
        self.rate = rate
        play = field("play") == "1"
        muted = field("muted") == "1"
    }
}

// A bookmark is paired with the public key of one app on this Mac. The
// private key stays in Keychain and is never part of the bundle or bookmark.
enum HandoffKey {
    static func lookup(create:Bool) -> SecKey? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let tag = Data((bundleID + ".bookmark.v1").utf8)
        let query: [CFString:Any] = [
            kSecClass:kSecClassKey, kSecAttrKeyType:kSecAttrKeyTypeRSA,
            kSecAttrKeyClass:kSecAttrKeyClassPrivate, kSecAttrApplicationTag:tag,
            kSecReturnRef:true
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary,&result)
        if status == errSecSuccess, let result, CFGetTypeID(result) == SecKeyGetTypeID() {
            return (result as! SecKey)
        }
        guard create, status == errSecItemNotFound else { return nil }
        let options: [CFString:Any] = [
            kSecAttrKeyType:kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits:2048,
            kSecPrivateKeyAttrs:[
                kSecAttrIsPermanent:true, kSecAttrIsExtractable:false,
                kSecAttrApplicationTag:tag, kSecAttrLabel:"NotchPlay browser handoff"
            ] as [CFString:Any]
        ]
        return SecKeyCreateRandomKey(options as CFDictionary,nil)
    }

    static func publicKey(_ key:SecKey) -> String? {
        guard let pub = SecKeyCopyPublicKey(key),
              let pkcs1 = SecKeyCopyExternalRepresentation(pub,nil) as Data?,
              pkcs1.count == 270 else { return nil }
        // Web Crypto expects SubjectPublicKeyInfo. Security exports the inner
        // PKCS#1 RSAPublicKey for this 2048-bit key (public exponent 65537).
        let header = Data([0x30,0x82,0x01,0x22,0x30,0x0d,0x06,0x09,0x2a,0x86,0x48,0x86,
                           0xf7,0x0d,0x01,0x01,0x01,0x05,0x00,0x03,0x82,0x01,0x0f,0x00])
        return (header + pkcs1).base64EncodedString()
    }
}
