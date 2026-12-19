import Foundation
import SwiftUI

enum CellType: Int {
    case empty = 0
    case wall = 1
    case mud = 2   // weight 5
    case water = 3 // weight 10
}

enum BrushTool: Int, CaseIterable, Identifiable {
    case wall = 0
    case mud = 1
    case water = 2
    case erase = 3
    case start = 4
    case goal = 5

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .wall: return "Wall"
        case .mud: return "Mud 5x"
        case .water: return "Water 10x"
        case .erase: return "Erase"
        case .start: return "Start"
        case .goal: return "Goal"
        }
    }
}

enum PathAlgorithm: String, CaseIterable, Identifiable {
    case aStar = "A*"
    case dijkstra = "Dijkstra"
    case greedy = "Greedy"
    case bfs = "BFS"

    var id: String { rawValue }
}

struct GridPoint: Hashable {
    let r: Int
    let c: Int
}

final class PathEngine: ObservableObject {
    let rows = 25
    let cols = 21

    @Published var grid: [[CellType]]
    @Published var start = GridPoint(r: 1, c: 1)
    @Published var goal = GridPoint(r: 23, c: 19)
    @Published var algorithm: PathAlgorithm = .aStar
    @Published var allowDiagonal: Bool = false

    @Published var visited: Set<GridPoint> = []
    @Published var frontier: Set<GridPoint> = []
    @Published var path: [GridPoint] = []
    @Published var isRunning: Bool = false
    @Published var visitedCount: Int = 0
    @Published var pathCost: Int = 0
    @Published var statusText: String = "Tap or drag to paint, then press Run."

    private var timer: Timer?
    private var openList: [(pt: GridPoint, priority: Double)] = []
    private var gScore: [GridPoint: Int] = [:]
    private var cameFrom: [GridPoint: GridPoint] = [:]

    init() {
        self.grid = Array(repeating: Array(repeating: .empty, count: 21), count: 25)
        generateRecursiveMaze()
    }

    func resetSearch() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        visited.removeAll()
        frontier.removeAll()
        path.removeAll()
        visitedCount = 0
        pathCost = 0
    }

    func clearBoard() {
        resetSearch()
        grid = Array(repeating: Array(repeating: .empty, count: cols), count: rows)
        statusText = "Board cleared."
    }

    func applyTool(_ tool: BrushTool, r: Int, c: Int) {
        guard r >= 0 && r < rows && c >= 0 && c < cols else { return }
        let pt = GridPoint(r: r, c: c)
        if isRunning { resetSearch() }
        switch tool {
        case .wall:
            if pt != start && pt != goal { grid[r][c] = .wall }
        case .mud:
            if pt != start && pt != goal { grid[r][c] = .mud }
        case .water:
            if pt != start && pt != goal { grid[r][c] = .water }
        case .erase:
            grid[r][c] = .empty
        case .start:
            grid[r][c] = .empty
            start = pt
        case .goal:
            grid[r][c] = .empty
            goal = pt
        }
    }

    func generateRecursiveMaze() {
        resetSearch()
        grid = Array(repeating: Array(repeating: .wall, count: cols), count: rows)
        var stack: [GridPoint] = [GridPoint(r: 1, c: 1)]
        grid[1][1] = .empty

        let dirs = [(-2, 0), (2, 0), (0, -2), (0, 2)]
        while let cur = stack.last {
            var candidates: [(GridPoint, GridPoint)] = []
            for (dr, dc) in dirs {
                let nr = cur.r + dr
                let nc = cur.c + dc
                if nr > 0 && nr < rows - 1 && nc > 0 && nc < cols - 1 && grid[nr][nc] == .wall {
                    candidates.append((GridPoint(r: cur.r + dr / 2, c: cur.c + dc / 2), GridPoint(r: nr, c: nc)))
                }
            }
            if let pick = candidates.randomElement() {
                grid[pick.0.r][pick.0.c] = .empty
                grid[pick.1.r][pick.1.c] = .empty
                stack.append(pick.1)
            } else {
                stack.removeLast()
            }
        }
        // Braid a few extra loops + weighted terrain patches for interesting A*/Dijkstra comparison
        for r in 2..<(rows - 2) {
            for c in 2..<(cols - 2) {
                if grid[r][c] == .wall && Int.random(in: 0..<100) < 9 {
                    grid[r][c] = Int.random(in: 0..<2) == 0 ? .mud : .empty
                } else if grid[r][c] == .empty && Int.random(in: 0..<100) < 6 {
                    grid[r][c] = .water
                }
            }
        }
        start = GridPoint(r: 1, c: 1)
        goal = GridPoint(r: rows - 2, c: cols - 2)
        grid[start.r][start.c] = .empty
        grid[goal.r][goal.c] = .empty
        statusText = "Generated maze with weighted mud & water."
    }

    func generateWeightedField() {
        resetSearch()
        grid = Array(repeating: Array(repeating: .empty, count: cols), count: rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let roll = Int.random(in: 0..<100)
                if roll < 22 { grid[r][c] = .wall }
                else if roll < 38 { grid[r][c] = .mud }
                else if roll < 48 { grid[r][c] = .water }
            }
        }
        grid[start.r][start.c] = .empty
        grid[goal.r][goal.c] = .empty
        statusText = "Generated random weighted terrain."
    }

    func startSearch() {
        resetSearch()
        openList = [(start, 0)]
        gScore = [start: 0]
        cameFrom = [:]
        frontier = [start]
        isRunning = true
        statusText = "Running \(algorithm.rawValue)..."

        timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            for _ in 0..<3 {
                if !self.stepOnce() { break }
            }
        }
    }

    private func heuristic(_ a: GridPoint, _ b: GridPoint) -> Double {
        let dr = abs(a.r - b.r)
        let dc = abs(a.c - b.c)
        return allowDiagonal ? Double(max(dr, dc)) : Double(dr + dc)
    }

    private func stepCost(_ pt: GridPoint) -> Int {
        switch grid[pt.r][pt.c] {
        case .empty: return 1
        case .mud: return 5
        case .water: return 10
        case .wall: return 9999
        }
    }

    @discardableResult
    private func stepOnce() -> Bool {
        guard !openList.isEmpty else {
            timer?.invalidate()
            timer = nil
            isRunning = false
            statusText = "No path exists."
            return false
        }

        let current: GridPoint
        if algorithm == .bfs {
            current = openList.removeFirst().pt
        } else {
            var bestIdx = 0
            for i in 1..<openList.count where openList[i].priority < openList[bestIdx].priority {
                bestIdx = i
            }
            current = openList.remove(at: bestIdx).pt
        }

        frontier.remove(current)
        if visited.contains(current) { return true }
        visited.insert(current)
        visitedCount = visited.count

        if current == goal {
            reconstructPath()
            timer?.invalidate()
            timer = nil
            isRunning = false
            statusText = "\(algorithm.rawValue): \(visitedCount) visited · cost \(pathCost) · \(path.count) steps"
            return false
        }

        let dirs = allowDiagonal
            ? [(-1,0),(1,0),(0,-1),(0,1),(-1,-1),(-1,1),(1,-1),(1,1)]
            : [(-1,0),(1,0),(0,-1),(0,1)]

        for (dr, dc) in dirs {
            let nr = current.r + dr
            let nc = current.c + dc
            guard nr >= 0 && nr < rows && nc >= 0 && nc < cols else { continue }
            guard grid[nr][nc] != .wall else { continue }
            let next = GridPoint(r: nr, c: nc)
            if visited.contains(next) { continue }

            let tentativeG = (gScore[current] ?? 0) + stepCost(next)
            if gScore[next] == nil || tentativeG < gScore[next]! {
                gScore[next] = tentativeG
                cameFrom[next] = current
                let h = heuristic(next, goal)
                let prio: Double
                switch algorithm {
                case .aStar: prio = Double(tentativeG) + h
                case .dijkstra: prio = Double(tentativeG)
                case .greedy: prio = h
                case .bfs: prio = 0
                }
                openList.append((next, prio))
                frontier.insert(next)
            }
        }
        return true
    }

    private func reconstructPath() {
        var cur = goal
        var rev: [GridPoint] = [cur]
        while let prev = cameFrom[cur] {
            rev.append(prev)
            cur = prev
        }
        path = Array(rev.reversed())
        pathCost = gScore[goal] ?? 0
    }
}
