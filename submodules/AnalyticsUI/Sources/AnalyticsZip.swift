import Foundation

/// Minimal streaming ZIP writer (stored entries, no compression).
/// It never keeps more than one chunk in memory, which keeps the export
/// within the Jetsam limits of iOS even for multi-gigabyte histories.
public final class AnalyticsZipWriter {
    private struct CentralDirectoryEntry {
        let name: Data
        let crc32: UInt32
        let size: UInt32
        let offset: UInt32
        let dosTime: UInt16
        let dosDate: UInt16
    }

    private let handle: FileHandle
    private var entries: [CentralDirectoryEntry] = []
    private var written: UInt64 = 0
    private var finished = false

    public init(url: URL) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: url.path) {
            try manager.removeItem(at: url)
        }
        manager.createFile(atPath: url.path, contents: nil, attributes: nil)
        self.handle = try FileHandle(forWritingTo: url)
    }

    deinit {
        try? self.handle.close()
    }

    public func addFile(at url: URL, entryName: String) throws {
        let source = try FileHandle(forReadingFrom: url)
        defer {
            try? source.close()
        }
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let fileSize = values.fileSize else {
            throw AnalyticsZipError.fileTooLarge
        }
        let size = UInt64(fileSize)
        guard size <= UInt64(UInt32.max) else {
            throw AnalyticsZipError.fileTooLarge
        }
        guard self.entries.count < 0xffff else {
            throw AnalyticsZipError.archiveTooLarge
        }
        let crc = try AnalyticsZipWriter.crc32OfFile(at: url)
        let (dosTime, dosDate) = AnalyticsZipWriter.dosTimestamp(Date())
        let headerOffset = self.written
        try self.writeLocalHeader(entryName: entryName, crc32: crc, size: UInt32(size), dosTime: dosTime, dosDate: dosDate)

        var copied: UInt64 = 0
        while true {
            let chunk = try source.read(upToCount: 1024 * 1024)
            guard let chunk, !chunk.isEmpty else {
                break
            }
            try self.handle.write(contentsOf: chunk)
            self.written += UInt64(chunk.count)
            copied += UInt64(chunk.count)
        }
        guard copied == size else {
            throw AnalyticsZipError.fileTooLarge
        }
        self.entries.append(CentralDirectoryEntry(name: Data(entryName.utf8), crc32: crc, size: UInt32(size), offset: UInt32(headerOffset), dosTime: dosTime, dosDate: dosDate))
    }

    public func addData(_ data: Data, entryName: String) throws {
        guard data.count <= Int(UInt32.max) else {
            throw AnalyticsZipError.fileTooLarge
        }
        guard self.entries.count < 0xffff else {
            throw AnalyticsZipError.archiveTooLarge
        }
        let crc = AnalyticsZipWriter.crc32(data)
        let (dosTime, dosDate) = AnalyticsZipWriter.dosTimestamp(Date())
        let headerOffset = self.written
        try self.writeLocalHeader(entryName: entryName, crc32: crc, size: UInt32(data.count), dosTime: dosTime, dosDate: dosDate)
        try self.handle.write(contentsOf: data)
        self.written += UInt64(data.count)
        self.entries.append(CentralDirectoryEntry(name: Data(entryName.utf8), crc32: crc, size: UInt32(data.count), offset: UInt32(headerOffset), dosTime: dosTime, dosDate: dosDate))
    }

    public func finish() throws {
        guard !self.finished else {
            return
        }
        guard self.entries.count < 0xffff, self.written <= UInt64(UInt32.max) else {
            throw AnalyticsZipError.archiveTooLarge
        }

        let centralDirectoryOffset = self.written
        for entry in self.entries {
            var data = Data()
            data.appendUInt32(0x02014b50)
            data.appendUInt16(20)
            data.appendUInt16(20)
            data.appendUInt16(0x0800)
            data.appendUInt16(0)
            data.appendUInt16(entry.dosTime)
            data.appendUInt16(entry.dosDate)
            data.appendUInt32(entry.crc32)
            data.appendUInt32(entry.size)
            data.appendUInt32(entry.size)
            data.appendUInt16(UInt16(entry.name.count))
            data.appendUInt16(0)
            data.appendUInt16(0)
            data.appendUInt16(0)
            data.appendUInt16(0)
            data.appendUInt32(0)
            data.appendUInt32(entry.offset)
            data.append(entry.name)
            try self.handle.write(contentsOf: data)
            self.written += UInt64(data.count)
        }

        guard self.written <= UInt64(UInt32.max) else {
            throw AnalyticsZipError.archiveTooLarge
        }
        var end = Data()
        end.appendUInt32(0x06054b50)
        end.appendUInt16(0)
        end.appendUInt16(0)
        end.appendUInt16(UInt16(self.entries.count))
        end.appendUInt16(UInt16(self.entries.count))
        end.appendUInt32(UInt32(self.written - centralDirectoryOffset))
        end.appendUInt32(UInt32(centralDirectoryOffset))
        end.appendUInt16(0)
        try self.handle.write(contentsOf: end)
        self.written += UInt64(end.count)
        self.finished = true
        try self.handle.close()
    }

    private func writeLocalHeader(entryName: String, crc32: UInt32, size: UInt32, dosTime: UInt16, dosDate: UInt16) throws {
        let name = Data(entryName.utf8)
        var data = Data()
        data.appendUInt32(0x04034b50)
        data.appendUInt16(20)
        data.appendUInt16(0x0800)
        data.appendUInt16(0)
        data.appendUInt16(dosTime)
        data.appendUInt16(dosDate)
        data.appendUInt32(crc32)
        data.appendUInt32(size)
        data.appendUInt32(size)
        data.appendUInt16(UInt16(name.count))
        data.appendUInt16(0)
        data.append(name)
        try self.handle.write(contentsOf: data)
        self.written += UInt64(data.count)
    }

    private static func dosTimestamp(_ date: Date) -> (UInt16, UInt16) {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, components.year ?? 1980)
        let month = max(1, components.month ?? 1)
        let day = max(1, components.day ?? 1)
        let hour = max(0, components.hour ?? 0)
        let minute = max(0, components.minute ?? 0)
        let second = max(0, components.second ?? 0)
        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }

    private static func crc32OfFile(at url: URL) throws -> UInt32 {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }
        var crc: UInt32 = 0xffffffff
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024)
            guard let chunk, !chunk.isEmpty else {
                break
            }
            crc = AnalyticsZipWriter.update(crc: crc, data: chunk)
        }
        return crc ^ 0xffffffff
    }

    private static let crcTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for index in 0 ..< 256 {
            var value = UInt32(index)
            for _ in 0 ..< 8 {
                if value & 1 != 0 {
                    value = 0xedb88320 ^ (value >> 1)
                } else {
                    value = value >> 1
                }
            }
            table[index] = value
        }
        return table
    }()

    private static func update(crc: UInt32, data: Data) -> UInt32 {
        var value = crc
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            for index in 0 ..< bytes.count {
                let tableIndex = Int((value ^ UInt32(bytes[index])) & 0xff)
                value = AnalyticsZipWriter.crcTable[tableIndex] ^ (value >> 8)
            }
        }
        return value
    }

    private static func crc32(_ data: Data) -> UInt32 {
        return AnalyticsZipWriter.update(crc: 0xffffffff, data: data) ^ 0xffffffff
    }
}

private enum AnalyticsZipError: Error {
    case fileTooLarge
    case archiveTooLarge
}

private extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        self.append(UInt8(value & 0xff))
        self.append(UInt8((value >> 8) & 0xff))
    }

    mutating func appendUInt32(_ value: UInt32) {
        self.append(UInt8(value & 0xff))
        self.append(UInt8((value >> 8) & 0xff))
        self.append(UInt8((value >> 16) & 0xff))
        self.append(UInt8((value >> 24) & 0xff))
    }
}
