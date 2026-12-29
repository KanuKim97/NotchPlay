import Foundation
import Security

@main struct Tests {
    static func testKey() -> SecKey {
        let options: [CFString:Any] = [kSecAttrKeyType:kSecAttrKeyTypeRSA,kSecAttrKeySizeInBits:2048]
        return SecKeyCreateRandomKey(options as CFDictionary,nil)!
    }

    static func main() throws {
        let key = testKey()
        let other = testKey()
        let pub = SecKeyCopyPublicKey(key)!
        let scheme = "notchplay-dev"
        let url = scheme + "://play?v=M7lc1UVf-VE&t=73&play=1&muted=1&volume=34&rate=1.25"
        func seal(_ payload:String,scheme:String = "notchplay-dev") -> URL {
            let box = SecKeyCreateEncryptedData(pub,.rsaEncryptionOAEPSHA256,Data(payload.utf8) as CFData,nil)! as Data
            let encoded = box.base64EncodedString().replacingOccurrences(of:"+",with:"-")
                .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
            return URL(string:scheme + "://play?box=" + encoded)!
        }
        func verify(_ request:Handoff?) {
            guard let req = request else { fatalError("No request") }
            precondition(req.link.id == "M7lc1UVf-VE" && req.link.start == 73 && req.play &&
                         req.muted && req.volume == 34 && req.rate == 1.25)
        }
        let sealed = seal(url)
        verify(Handoff(sealed,privateKey:{key}))
        precondition(Handoff(sealed,privateKey:{other}) == nil)
        precondition(Handoff(sealed,privateKey:{nil}) == nil)
        for input in [url, sealed.absoluteString + "&t=1", sealed.absoluteString + "#x",
                      sealed.absoluteString.replacingOccurrences(of:"//play",with:"//user@play")] {
            precondition(Handoff(URL(string:input)!,privateKey:{fatalError("Malformed input accessed key")}) == nil)
        }
        for (from,to) in [(scheme,"https"), ("//play","//echo"), ("73","-2"), ("M7lc1UVf-VE","not_a_valid_id"), ("rate=1.25","rate=NaN"), ("34","101"), ("play=1","play=9"), ("muted=1","muted=0&muted=1")] {
            precondition(Handoff(seal(url.replacingOccurrences(of:from,with:to)),privateKey:{key}) == nil)
        }
        for target in ["notchplay-preview","notchplay"] {
            let routed = seal(url.replacingOccurrences(of:scheme,with:target),scheme:target)
            verify(Handoff(routed,scheme:target,privateKey:{key}))
            precondition(Handoff(routed,privateKey:{key}) == nil)
            precondition(Handoff(seal(url,scheme:target),scheme:target,privateKey:{key}) == nil)
        }

        let browser = Process()
        let pipe = Pipe()
        browser.executableURL = URL(fileURLWithPath:"/usr/bin/env")
        browser.arguments = ["node","Tools/Browser.cjs","--encrypt",HandoffKey.publicKey(key)!]
        browser.standardOutput = pipe
        try browser.run()
        browser.waitUntilExit()
        precondition(browser.terminationStatus == 0)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let inbound = URL(string:String(decoding:data,as:UTF8.self))!
        verify(Handoff(inbound,privateKey:{key}))
        print("Swift recipient binding, field validation and Web Crypto interoperability passed")
    }
}
