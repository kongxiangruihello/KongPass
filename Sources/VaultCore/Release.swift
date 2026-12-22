import Foundation
import CryptoKit

public struct Release: Decodable {
    public struct Asset: Decodable {
        public let name: String
        public let digest: String?
        public let size: Int
        public func verify(_ bytes: Data) -> Bool {
            bytes.count == size && digest == "sha256:" + SHA256.hash(data: bytes).map { String(format:"%02x",$0) }.joined()
        }
    }
    public let tag_name: String
    public let draft: Bool
    public let assets: [Asset]
    public var version: String { String(tag_name.dropFirst()) }
    public var package: Asset? {
        assets.first { $0.name == "KongPass-\(version).zip" && $0.size > 0 && $0.size <= 64*1024*1024 &&
            $0.digest?.count == 71 && $0.digest?.hasPrefix("sha256:") == true }
    }
    public static func next(_ data: Data, after current: String) throws -> Release? {
        let releases = try JSONDecoder().decode([Release].self, from:data)
        let base = current.split(separator:".").compactMap { Int($0) }
        guard base.count == 3 else { throw Failure.invalid }
        return releases.filter { r in
            let v = r.version.split(separator:".").compactMap { Int($0) }
            return !r.draft && v.count == 3 && v.allSatisfy { $0 >= 0 } &&
                "v" + v.map(String.init).joined(separator:".") == r.tag_name && base.lexicographicallyPrecedes(v)
        }.max { $0.version.compare($1.version,options:.numeric) == .orderedAscending }
    }
}
