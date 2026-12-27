import Foundation

enum SessionStore {
    static var directory: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("takes", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func audioURL(for take: SavedTake) -> URL {
        directory.appendingPathComponent(take.audioFileName)
    }

    static func load() -> [SavedTake] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(SavedTake.self, from: data)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func save(_ take: SavedTake) {
        let url = directory.appendingPathComponent("\(take.id.uuidString).json")
        guard let data = try? JSONEncoder().encode(take) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func delete(_ takes: [SavedTake]) {
        for take in takes {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent("\(take.id.uuidString).json"))
            try? FileManager.default.removeItem(at: audioURL(for: take))
        }
    }

    static func writeWav(samples: [Float], sampleRate: Int, to url: URL) throws {
        let dataSize = samples.count * 2
        var data = Data()
        func append(_ string: String) { data.append(contentsOf: string.utf8) }
        func append32(_ value: UInt32) {
            var little = value.littleEndian
            data.append(Data(bytes: &little, count: 4))
        }
        func append16(_ value: UInt16) {
            var little = value.littleEndian
            data.append(Data(bytes: &little, count: 2))
        }

        append("RIFF")
        append32(UInt32(36 + dataSize))
        append("WAVE")
        append("fmt ")
        append32(16)
        append16(1)
        append16(1)
        append32(UInt32(sampleRate))
        append32(UInt32(sampleRate * 2))
        append16(2)
        append16(16)
        append("data")
        append32(UInt32(dataSize))

        var pcm = Data(count: dataSize)
        pcm.withUnsafeMutableBytes { raw in
            let dest = raw.bindMemory(to: Int16.self)
            for index in samples.indices {
                let clipped = max(-1, min(1, samples[index]))
                dest[index] = Int16(clipped * 32767).littleEndian
            }
        }
        data.append(pcm)
        try data.write(to: url, options: .atomic)
    }
}
