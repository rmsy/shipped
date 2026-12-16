// HistoryLayout.swift
// Where History's cells sit, and the lens from the History board: the
// cell under the finger (or the selected one) grows by 42%, and its
// neighbours by less the further they are.
import CoreGraphics
import Foundation

struct HistoryLayout: Equatable {
    /// The grid's width.
    let width: CGFloat
    /// A cell's side: the board's 42 points, smaller only when seven don't
    /// fit, as on a 375-point-wide phone.
    let side: CGFloat

    init(width: CGFloat) {
        self.width = width
        side = max(0, min(Size.historyCell, (width - Spacing.xs * 6) / 7))
    }

    /// The board's grid: seven 42-point cells and their gaps.
    static let board = HistoryLayout(width: Size.historyCell * 7 + Spacing.xs * 6)

    /// From one cell's centre to the next, across or down.
    var pitch: CGFloat { side + Spacing.xs }

    /// Where the first column starts: the row is centred.
    var leading: CGFloat { (width - (side * 7 + Spacing.xs * 6)) / 2 }

    /// Where a point in the grid falls, in cells: x is the column and y the
    /// row, each 0 at the first cell's centre, clamped to the grid.
    func position(of point: CGPoint, rows: Int) -> CGPoint {
        guard pitch > 0 else { return .zero }
        let column = (point.x - leading - side / 2) / pitch
        let row = (point.y - side / 2) / pitch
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
