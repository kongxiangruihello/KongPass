import Foundation
import CryptoKit

public struct Release: Decodable {
    public struct Asset: Decodable {
        public let name: String
        public let digest: String?
        public let size: Int
        public func verifyFile(_ url:URL) throws -> Bool {
            guard size > 0, size <= Box.limit else { return false }
            var file = url
            file.removeAllCachedResourceValues()
            let attrs = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, attrs.fileSize == size else { return false }
            let input = try FileHandle(forReadingFrom:url)
            defer { try? input.close() }
            var hash = SHA256()
            var count = 0
            while let block = try input.read(upToCount:256*1024), !block.isEmpty {
                count += block.count
                guard count <= size else { return false }
                hash.update(data:block)
            }
            return count == size && digest == "sha256:" + hash.finalize().map { String(format:"%02x",$0) }.joined()
        }
        public func verify(_ bytes: Data) -> Bool {
            bytes.count == size && digest == "sha256:" + SHA256.hash(data: bytes).map { String(format:"%02x",$0) }.joined()
        }
    }
    public let body: String?
    public let tag_name: String
    public let draft: Bool
    public let assets: [Asset]
    public var version: String { String(tag_name.dropFirst()) }
    public var package: Asset? {
        let matches = assets.filter { $0.name == "KongPass-\(version).zip" }
        guard matches.count == 1, let asset = matches.first, asset.size > 0, asset.size <= Box.limit,
              let digest = asset.digest, digest.hasPrefix("sha256:"), digest.utf8.count == 71,
              digest.utf8.dropFirst(7).allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        return asset
    }
    public static func downloadURL(_ url:URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased() else { return false }
        return ["github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(host)
    }
    public static func next(_ data: Data, after current: String) throws -> Release? {
        let releases = try JSONDecoder().decode([Release].self, from:data)
        let base = current.split(separator:".").compactMap { Int($0) }
        guard base.count == 3, base.allSatisfy({ $0 >= 0 }), base.map(String.init).joined(separator:".") == current else { throw Failure.invalid }
        let eligible = releases.filter { r in
            let v = r.version.split(separator:".").compactMap { Int($0) }
            return !r.draft && v.count == 3 && v.allSatisfy { $0 >= 0 } &&
                "v" + v.map(String.init).joined(separator:".") == r.tag_name && base.lexicographicallyPrecedes(v)
        }
        guard let newest = eligible.max(by:{ a,b in
            let lhs = a.version.split(separator:".").compactMap { Int($0) }
            return lhs.lexicographicallyPrecedes(b.version.split(separator:".").compactMap { Int($0) })
        }) else { return nil }
        guard eligible.filter({ $0.tag_name == newest.tag_name }).count == 1 else { throw Failure.invalid }
        return newest
    }
}
