// HistoryLayout.swift
// Where History's cells sit, and the lens from the History board: the
// cell under the finger (or the selected one) grows by 42%, and its
// neighbours by less the further they are.
import CoreGraphics
import Foundation

/// The board's grid, scaled to the width it has: seven columns from edge to
/// edge, the gaps between them a little wider than the gaps between rows.
struct HistoryLayout: Equatable {
    /// A cell's side.
    let side: CGFloat
    /// Between one column and the next.
    let columnSpacing: CGFloat
    /// Between one row and the next.
    let rowSpacing: CGFloat

    /// The board's grid at its own size, 346 points wide.
    static let board = HistoryLayout(width: boardWidth)
    private static let boardWidth: CGFloat = 346
    /// The grid stops growing here, wider than any phone's: on an iPad it
    /// keeps this width, from the leading margin.
    static let maximumWidth: CGFloat = 420

    init(width: CGFloat) {
        let scale = max(0, min(width, Self.maximumWidth)) / Self.boardWidth
        side = Size.historyCell * scale
        columnSpacing = (Self.boardWidth - Size.historyCell * 7) / 6 * scale
        rowSpacing = Spacing.xs * scale
    }

    /// From one cell's centre to the next, across.
    var columnPitch: CGFloat { side + columnSpacing }

    /// From one cell's centre to the next, down.
    var rowPitch: CGFloat { side + rowSpacing }

    /// Where a point in the grid falls, in cells: x is the column and y the
    /// row, each 0 at the first cell's centre, clamped to the grid.
    func position(of point: CGPoint, rows: Int) -> CGPoint {
        guard side > 0 else { return .zero }
        let column = (point.x - side / 2) / columnPitch
        let row = (point.y - side / 2) / rowPitch
        return CGPoint(x: min(max(column, 0), 6), y: min(max(row, 0), CGFloat(max(rows - 1, 0))))
    }

    /// The cell nearest a point in the grid.
    func cell(at point: CGPoint, rows: Int) -> (row: Int, column: Int) {
        let position = position(of: point, rows: rows)
        return (Int(position.y.rounded()), Int(position.x.rounded()))
    }

    /// The board's lens: how much a cell at `row`, `column` grows with the
    /// lens centred on `centre` (in cells).
    static func scale(row: Int, column: Int, centre: CGPoint) -> CGFloat {
        let dx = CGFloat(column) - centre.x
        let dy = CGFloat(row) - centre.y
        return 1 + 0.42 * exp(-(dx * dx + dy * dy) / 1.5)
    }
}
