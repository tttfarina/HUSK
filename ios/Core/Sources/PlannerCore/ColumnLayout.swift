import Foundation

/// Where a block sits when blocks overlap in time.
public struct ColumnPlacement: Equatable, Sendable {
    /// 0 = left column.
    public let column: Int
    /// Number of columns in this group of overlapping blocks (1 or 2).
    public let columnCount: Int
    /// True when more than two blocks overlap and this one had to share a column: the view offsets it so it stays visible.
    public let sharesColumn: Bool
}

public enum ColumnLayout {
    public static let maxColumns = 2

    /// Places blocks in at most two columns. Blocks that do not overlap anything take the full width.
    /// Deterministic: sorted by start, then end, then title, then id.
    public static func place(_ blocks: [PlannerBlock]) -> [UUID: ColumnPlacement] {
        var result: [UUID: ColumnPlacement] = [:]
        var cluster: [(block: PlannerBlock, column: Int, shares: Bool)] = []
        var columnEnds: [Int] = []
        var clusterEnd = Int.min

        func flush() {
            let count = max(columnEnds.count, 1)
            for item in cluster {
                result[item.block.id] = ColumnPlacement(column: item.column, columnCount: count, sharesColumn: item.shares)
            }
            cluster.removeAll()
            columnEnds.removeAll()
        }

        for block in PlannerLogic.sorted(blocks) {
            if block.startMinute >= clusterEnd { flush() }
            clusterEnd = cluster.isEmpty ? block.endMinute : max(clusterEnd, block.endMinute)

            if let free = columnEnds.firstIndex(where: { $0 <= block.startMinute }) {
                columnEnds[free] = block.endMinute
                cluster.append((block, free, false))
            } else if columnEnds.count < maxColumns {
                columnEnds.append(block.endMinute)
                cluster.append((block, columnEnds.count - 1, false))
            } else {
                // Third simultaneous block: share the column that frees up first.
                var best = 0
                for index in columnEnds.indices where columnEnds[index] < columnEnds[best] { best = index }
                columnEnds[best] = max(columnEnds[best], block.endMinute)
                cluster.append((block, best, true))
            }
        }
        flush()
        return result
    }

    /// Ids of the blocks that overlap at least one other block. Done and "to replan" blocks are ignored
    /// because they no longer compete for time.
    public static func overlappingIDs(_ blocks: [PlannerBlock]) -> Set<UUID> {
        let active = blocks.filter { !$0.isDone && !$0.needsReplanning }
        var ids = Set<UUID>()
        for (index, a) in active.enumerated() {
            for b in active[(index + 1)...] where a.overlaps(b) {
                ids.insert(a.id)
                ids.insert(b.id)
            }
        }
        return ids
    }
}
