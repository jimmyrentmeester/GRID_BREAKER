import CoreGraphics

/// Where everything sits, in points of the full screen. Shared by the Metal scene,
/// the SwiftUI HUD and touch input, so the three can never disagree.
struct BreachLayout: Equatable {
    var size = CGSize(width: 390, height: 844)
    var top: CGFloat = 14
    var board = CGRect.zero
    var core = CGPoint.zero
    var coreRadius: CGFloat = 100
    /// Height of the big words, clear of what they talk about.
    var headlineY: CGFloat = 0

    init() {}

    init(size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) {
        self.size = size
        top = max(14, safeTop + 4)
        let side = min(size.width - 24, size.height * 0.485, 620)
        board = CGRect(x: (size.width - side) / 2,
                       y: size.height - side - max(18, safeBottom + 8),
                       width: side, height: side)
        headlineY = board.minY - 84
        let upper = top + 54, lower = board.minY - 52
        core = CGPoint(x: size.width / 2, y: (upper + lower) / 2)
        coreRadius = max(40, min((lower - upper - 24) / 3, size.width * 0.32, 190))
    }

    /// The small screen of an example: no words, so a bigger board and the target close above it.
    init(example size: CGSize) {
        self.size = size
        let side = min(size.width - 16, size.height * 0.66)
        board = CGRect(x: (size.width - side) / 2, y: size.height - side - 8, width: side, height: side)
        headlineY = board.minY - 14
        core = CGPoint(x: size.width / 2, y: board.minY / 2)
        coreRadius = max(16, (board.minY / 2 - 6) / 1.5)
    }

    /// The Loadout screen: core and board share the free part of the screen, `room`.
    init(room: CGRect, in size: CGSize) {
        self.size = size
        let side = min(room.width, room.height * 0.68)
        board = CGRect(x: room.midX - side / 2, y: room.maxY - side, width: side, height: side)
        headlineY = board.minY
        let above = room.height - side
        core = CGPoint(x: room.midX, y: room.minY + above / 2)
        coreRadius = max(14, (above / 2 - 4) / 1.5)
    }

    /// Top edge of the RAM bar.
    var barY: CGFloat { board.minY - 34 }

    func cellSize(_ columns: Int) -> CGFloat { board.width / CGFloat(columns) }

    func center(of cell: Int, columns: Int) -> CGPoint {
        let side = cellSize(columns)
        return CGPoint(x: board.minX + (CGFloat(cell % columns) + 0.5) * side,
                       y: board.minY + (CGFloat(cell / columns) + 0.5) * side)
    }

    /// Screen point to grid units, the only coordinates the engine understands.
    func grid(_ point: CGPoint, columns: Int) -> CGPoint {
        let side = cellSize(columns)
        return CGPoint(x: (point.x - board.minX) / side, y: (point.y - board.minY) / side)
    }
}
