//
//  RemoteImageCache.swift
//  CampuraOne
//
//  Created by LShayc1own on 25/05/2026.
//

import UIKit

actor RemoteImageCache {
    
    static let shared = RemoteImageCache()
    
    nonisolated private struct DiskRecord: Codable {
        let urlString: String
        let fileName: String
    }
    
    private final class Entry {
        let url: URL
        let image: UIImage
        init(url: URL, image: UIImage) {
            self.url = url
            self.image = image
        }
    }

    private let memoryCache = NSCache<NSString, Entry>()
    private let fileManager = FileManager.default
    private let cacheDirectory: URL
    private let recordsDirectory: URL
    private let imagesDirectory: URL
    
    private init() {
        memoryCache.countLimit = 200
        memoryCache.totalCostLimit = 64 * 1024 * 1024
        
        let baseDirectory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheDirectory = baseDirectory.appendingPathComponent("CampuraOneRemoteImageCache", isDirectory: true)
        recordsDirectory = cacheDirectory.appendingPathComponent("Records", isDirectory: true)
        imagesDirectory = cacheDirectory.appendingPathComponent("Images", isDirectory: true)
    }

    // MARK: - Public: CacheKey based cache
    
    func image(for cacheKey: String, url: URL) -> UIImage? {
        let memoryKey = memoryKey(for: cacheKey)
        
        if let entry = memoryCache.object(forKey: memoryKey), entry.url == url {
            return entry.image
        }
        
        guard let record = diskRecord(for: cacheKey),
              record.urlString == url.absoluteString else {
            removeDiskImageAndRecord(for: cacheKey)
            return nil
        }
        
        let imageFileURL = imagesDirectory.appendingPathComponent(record.fileName)
        guard let data = try? Data(contentsOf: imageFileURL),
              let image = UIImage(data: data) else {
            removeDiskImageAndRecord(for: cacheKey)
            return nil
        }
        
        return remember(image, url: url, key: memoryKey)
    }
    
    // Preserve full resolution for the photo viewer. Keep the original encoded
    // bytes rather than decoding and re-encoding a second lossy JPEG.
    func store(_ data: Data, for cacheKey: String, url: URL) -> UIImage? {
        guard !Task.isCancelled, let image = UIImage(data: data) else { return nil }
        let prepared = remember(image, url: url, key: memoryKey(for: cacheKey))
        createCacheDirectoriesIfNeeded()
        let fileName = safeFileName(for: cacheKey) + ".image"
        let imageFileURL = imagesDirectory.appendingPathComponent(fileName)
        let previous = diskRecord(for: cacheKey)
        do {
            try data.write(to: imageFileURL, options: .atomic)
            try saveDiskRecord(DiskRecord(urlString: url.absoluteString, fileName: fileName), for: cacheKey)
            if let previous, previous.fileName != fileName {
                try? fileManager.removeItem(at: imagesDirectory.appendingPathComponent(previous.fileName))
            }
        } catch {
            try? fileManager.removeItem(at: imageFileURL)
        }
        return prepared
    }

    private func remember(_ image: UIImage, url: URL, key: NSString) -> UIImage {
        let prepared = image.preparingForDisplay() ?? image
        let cost = prepared.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        memoryCache.setObject(Entry(url: url, image: prepared), forKey: key, cost: cost)
        return prepared
    }

    func removeImage(for cacheKey: String) {
        memoryCache.removeObject(forKey: memoryKey(for: cacheKey))
        removeDiskImageAndRecord(for: cacheKey)
    }
    
    func removeAllImages() {
        memoryCache.removeAllObjects()
        try? fileManager.removeItem(at: cacheDirectory)
        createCacheDirectoriesIfNeeded()
    }
    
    // MARK: - Public: URL based compatibility cache
    
    func image(for url: URL) -> UIImage? {
        image(for: url.absoluteString, url: url)
    }
    
    func removeImage(for url: URL) {
        removeImage(for: url.absoluteString)
    }
    
    // MARK: - Private
    
    private func createCacheDirectoriesIfNeeded() {
        try? fileManager.createDirectory(
            at: recordsDirectory,
            withIntermediateDirectories: true
        )
        try? fileManager.createDirectory(
            at: imagesDirectory,
            withIntermediateDirectories: true
        )
    }
    
    private func memoryKey(for cacheKey: String) -> NSString {
        cacheKey as NSString
    }
    
    private func recordURL(for cacheKey: String) -> URL {
        recordsDirectory.appendingPathComponent(safeFileName(for: cacheKey) + ".json")
    }
    
    private func diskRecord(for cacheKey: String) -> DiskRecord? {
        let url = recordURL(for: cacheKey)
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(DiskRecord.self, from: data)
    }
    
    private func saveDiskRecord(_ record: DiskRecord, for cacheKey: String) throws {
        let data = try JSONEncoder().encode(record)
        try data.write(to: recordURL(for: cacheKey), options: .atomic)
    }
    
    private func removeDiskImageAndRecord(for cacheKey: String) {
        if let record = diskRecord(for: cacheKey) {
            let imageFileURL = imagesDirectory.appendingPathComponent(record.fileName)
            try? fileManager.removeItem(at: imageFileURL)
        }
        
        try? fileManager.removeItem(at: recordURL(for: cacheKey))
    }
    
    private func safeFileName(for cacheKey: String) -> String {
        let allowedCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = cacheKey.unicodeScalars.map { scalar -> Character in
            allowedCharacters.contains(scalar) ? Character(scalar) : "_"
        }
        let result = String(scalars)
        return result.isEmpty ? UUID().uuidString : result
    }
}

// 兼容旧代码：之前头像专用的 AvatarImageCache 现在指向通用图片缓存。
typealias AvatarImageCache = RemoteImageCache
