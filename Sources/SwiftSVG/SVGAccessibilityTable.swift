#if canImport(UIKit) && !(canImport(AppKit) && !targetEnvironment(macCatalyst))
import UIKit

extension SVGInteractionBridge.Action {
	static func make(for node: SVGInteractionScene.Node) -> SVGInteractionBridge.Action {
		switch node.role {
		case "table", "grid", "treegrid": SVGInteractionBridge.Table()
		case "cell", "gridcell", "columnheader", "rowheader": SVGInteractionBridge.Cell()
		default: SVGInteractionBridge.Action()
		}
	}
}

extension SVGInteractionBridge {
	final class Cell: Action, UIAccessibilityContainerDataTableCell {
		var rows = NSRange(location: NSNotFound, length: 0)
		var columns = NSRange(location: NSNotFound, length: 0)
		var role = ""

		func reset() {
			rows = NSRange(location: NSNotFound, length: 0)
			columns = NSRange(location: NSNotFound, length: 0)
			role = ""
		}

		override func detach() {
			reset()
			super.detach()
		}

		func accessibilityRowRange() -> NSRange { rows }
		func accessibilityColumnRange() -> NSRange { columns }
	}

	/// Store only mounted cells. A virtual table can declare millions of
	/// rows, a sparse set of columns or a span larger than the visible area.
	final class Table: Action, UIAccessibilityContainerDataTable {
		private var cells: [Cell] = []
		private var rows = 0
		private var columns = 0
		private var nextRow = 0
		private var row = 0
		private var nextColumn = 0
		private var spanning: [Cell] = []
		private var occupied: ArraySlice<NSRange> = []
		var elements: [UIView] = []

		func reset() {
			accessibilityElements = nil
			elements.removeAll()
			cells.removeAll()
			spanning.removeAll()
			occupied = []
			rows = 0
			columns = 0
			nextRow = 0
			row = 0
			nextColumn = 0
		}

		override func detach() {
			reset()
			super.detach()
		}

		func start(_ node: SVGInteractionScene.Node) {
			reset()
			accessibilityContainerType = .dataTable
			isAccessibilityElement = false
			guard node.isAccessible else { return }
			rows = node.attributes["aria-rowcount"].flatMap(node.positive) ?? 0
			columns = node.attributes["aria-colcount"].flatMap(node.positive) ?? 0
		}

		func startRow(_ node: SVGInteractionScene.Node) {
			row = node.accessibilityRange("row", startingAt: nextRow).location
			nextRow = row + 1
			rows = max(rows, nextRow)
			nextColumn = node.accessibilityRange("col").location
			// Skip whole spans instead of visiting the columns of a sparse row.
			spanning.removeAll { NSMaxRange($0.rows) <= row }
			occupied = spanning.filter { NSLocationInRange(row, $0.rows) }
				.map(\.columns).sorted { $0.location < $1.location }[...]
		}

		func add(_ cell: Cell, for node: SVGInteractionScene.Node) {
			cell.role = node.role
			cell.rows = node.accessibilityRange("row", startingAt: row)
			cell.columns = node.accessibilityRange("col", startingAt: nextColumn)
			if node.attributes["aria-colindex"].flatMap(node.positive) == nil {
				while let range = occupied.first, range.location < NSMaxRange(cell.columns) {
					occupied.removeFirst()
					if NSMaxRange(range) > cell.columns.location {
						cell.columns = node.accessibilityRange("col", startingAt: NSMaxRange(range))
					}
				}
			}
			cells.append(cell)
			if cell.rows.length > 1 { spanning.append(cell) }
			nextColumn = NSMaxRange(cell.columns)
			rows = max(rows, NSMaxRange(cell.rows))
			columns = max(columns, nextColumn)
		}

		func accessibilityRowCount() -> Int { rows }
		func accessibilityColumnCount() -> Int { columns }

		func accessibilityDataTableCellElement(forRow row: Int, column: Int) -> (any UIAccessibilityContainerDataTableCell)? {
			guard row >= 0, column >= 0, row < rows, column < columns else { return nil }
			return cells.first { NSLocationInRange(row, $0.rows) && NSLocationInRange(column, $0.columns) }
		}

		func accessibilityHeaderElements(forRow row: Int) -> [any UIAccessibilityContainerDataTableCell]? {
			guard row >= 0, row < rows else { return nil }
			return cells.filter { $0.role == "rowheader" && NSLocationInRange(row, $0.rows) }
		}

		func accessibilityHeaderElements(forColumn column: Int) -> [any UIAccessibilityContainerDataTableCell]? {
			guard column >= 0, column < columns else { return nil }
			return cells.filter { $0.role == "columnheader" && NSLocationInRange(column, $0.columns) }
		}
	}
}

extension SVGInteractionBridge.Surface {
	/// The transparent input views are siblings. Group their accessibility
	/// elements by the nearest table without changing pointer hit testing.
	func configureContainers(tree: SVGAccessibility, nodes: [SVGInteractionScene.Node],
							 actions: [SVGInteractionBridge.Action]) {
		var owners = [SVGInteractionBridge.Table?](repeating: nil, count: nodes.count)
		var top: [UIView] = []
		for (i, action) in actions.enumerated() {
			(action as? SVGInteractionBridge.Cell)?.reset()
			(action as? SVGInteractionBridge.Table)?.start(nodes[i])
		}
		// Traverse resolved ownership order. Keep the actual view hierarchy
		// unchanged so an accessibility relationship cannot intercept a tap.
		var stack = Array(tree.roots.reversed())
		while let i = stack.popLast() {
			let action = actions[i], node = nodes[i]
			stack.append(contentsOf: tree.items[i].children.reversed())
			let parent = tree.items[i].parent.flatMap { owners[$0] }
			owners[i] = (action as? SVGInteractionBridge.Table) ?? parent
			guard let parent else { top.append(action); continue }
			if node.role == "row" {
				parent.startRow(node)
				action.isAccessibilityElement = false
				continue
			}
			if let cell = action as? SVGInteractionBridge.Cell {
				parent.add(cell, for: node)
			}
			parent.elements.append(action)
		}
		for case let table as SVGInteractionBridge.Table in actions {
			table.accessibilityElements = table.elements
		}
		accessibilityElements = top
	}
}
#endif
