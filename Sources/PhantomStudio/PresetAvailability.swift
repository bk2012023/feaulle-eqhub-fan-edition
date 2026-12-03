import Foundation

enum PresetAvailability {
    static func localCounts(productIDs: [Int]) -> [Int: Int] {
        var counts: [Int: Int] = [:]
        for id in Set(productIDs) {
            counts[id] = PhantomCatalog.localPresetCount(productID: id)
        }
        return counts
    }

    static func refresh(productIDs: [Int],
                        fetch: @escaping @Sendable (Int) async throws -> Int = {
                            try await PhantomCatalog.publicPresetCount(productID: $0)
                        }) async throws -> [Int: Int] {
        try Task.checkCancellation()
        let ids = Set(productIDs).filter { ProductCatalog.product($0) != nil }.sorted()
        var remaining = ids.makeIterator()
        return try await withThrowingTaskGroup(of: (Int, Int?).self) { jobs in
            func scheduleNext() {
                guard let id = remaining.next() else { return }
                jobs.addTask {
                    try Task.checkCancellation()
                    do { return (id, try await fetch(id)) }
                    catch {
                        try Task.checkCancellation()
                        return (id, nil)
                    }
                }
            }
            for _ in 0..<min(3, ids.count) { scheduleNext() }
            var confirmed: [Int: Int] = [:]
            while let (id, count) = try await jobs.next() {
                try Task.checkCancellation()
                confirmed[id] = count
                scheduleNext()
            }
            return confirmed
        }
    }
}
