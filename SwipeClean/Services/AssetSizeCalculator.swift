import Foundation
@preconcurrency import Photos

/// Thread-safe cache and background calculator for exact `PHAsset` byte sizes
/// using `PHAssetResource.assetResources(for:)` and the `fileSize` resource key.
final class AssetSizeCache: @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [String: Int64] = [:]

    func cachedSize(for localIdentifier: String) -> Int64? {
        lock.lock()
        defer { lock.unlock() }
        return cache[localIdentifier]
    }

    func storeSize(_ size: Int64, for localIdentifier: String) {
        lock.lock()
        cache[localIdentifier] = size
        lock.unlock()
    }

    func clear() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }

    static func computeExactByteSize(for asset: PHAsset) -> Int64 {
        let resources = PHAssetResource.assetResources(for: asset)
        var totalSize: Int64 = 0
        for resource in resources {
            if let size = resource.value(forKey: "fileSize") as? Int64 {
                totalSize += size
            } else if let number = resource.value(forKey: "fileSize") as? NSNumber {
                totalSize += number.int64Value
            }
        }
        return totalSize
    }

    func byteSize(for asset: PHAsset) async -> Int64 {
        let identifier = asset.localIdentifier
        if let existing = cachedSize(for: identifier) {
            return existing
        }

        let computed = await Task.detached(priority: .utility) {
            Self.computeExactByteSize(for: asset)
        }.value

        storeSize(computed, for: identifier)
        return computed
    }

    func totalCachedOrComputedSize(for assets: [PHAsset]) async -> Int64 {
        var total: Int64 = 0
        for asset in assets {
            if Task.isCancelled { break }
            total += await byteSize(for: asset)
        }
        return total
    }

    func resolveSizes(
        for assets: [PHAsset],
        progressHandler: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> [String: Int64] {
        let totalCount = assets.count
        guard totalCount > 0 else { return [:] }

        var results: [String: Int64] = [:]
        results.reserveCapacity(totalCount)

        var uncached: [PHAsset] = []
        for asset in assets {
            if let existing = cachedSize(for: asset.localIdentifier) {
                results[asset.localIdentifier] = existing
            } else {
                uncached.append(asset)
            }
        }

        var completedCount = totalCount - uncached.count
        if let progressHandler {
            progressHandler(completedCount, totalCount)
        }

        guard !uncached.isEmpty else {
            return results
        }

        let chunkSize = 32
        for startIndex in stride(from: 0, to: uncached.count, by: chunkSize) {
            if Task.isCancelled { break }
            let endIndex = min(startIndex + chunkSize, uncached.count)
            let chunk = Array(uncached[startIndex..<endIndex])

            let chunkSizes: [(String, Int64)] = await Task.detached(priority: .userInitiated) {
                var pairs: [(String, Int64)] = []
                pairs.reserveCapacity(chunk.count)
                for item in chunk {
                    if Task.isCancelled { break }
                    pairs.append((item.localIdentifier, Self.computeExactByteSize(for: item)))
                }
                return pairs
            }.value

            for (identifier, bytes) in chunkSizes {
                storeSize(bytes, for: identifier)
                results[identifier] = bytes
            }

            completedCount += chunkSizes.count
            if let progressHandler {
                progressHandler(completedCount, totalCount)
            }
        }

        return results
    }
}
