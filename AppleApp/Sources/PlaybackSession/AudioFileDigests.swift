import Foundation

/// Actor-owned digests for repeated reads of the same local audio. The inode
/// catches atomic replacements and ctime catches edits with a restored mtime.
struct AudioFileDigests {
    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modified: timespec
        let changed: timespec

        init?(_ path: String) {
            var info = stat()
            guard lstat(path, &info) == 0,
                  (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { return nil }
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            #if canImport(Darwin)
            modified = info.st_mtimespec
            changed = info.st_ctimespec
            #else
            modified = info.st_mtim
            changed = info.st_ctim
            #endif
        }

        static func == (a: Self, b: Self) -> Bool {
            a.device == b.device && a.inode == b.inode && a.size == b.size &&
            a.modified.tv_sec == b.modified.tv_sec && a.modified.tv_nsec == b.modified.tv_nsec &&
            a.changed.tv_sec == b.changed.tv_sec && a.changed.tv_nsec == b.changed.tv_nsec
        }
    }

    private var entries: [String: (stamp: Stamp, digest: String)] = [:]

    mutating func digest(_ path: String, read: (String) -> String?) -> String? {
        guard let before = Stamp(path) else {
            entries[path] = nil
            return read(path)
        }
        if let hit = entries[path], hit.stamp == before { return hit.digest }
        entries[path] = nil
        guard let digest = read(path), Stamp(path) == before else { return nil }
        if entries.count >= 256 { entries.removeAll(keepingCapacity: true) }
        entries[path] = (before, digest)
        return digest
    }

    mutating func forget(_ path: String) { entries[path] = nil }
}
