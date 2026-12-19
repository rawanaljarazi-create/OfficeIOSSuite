import Foundation
import SwiftUI

struct Orb: Identifiable {
    let id = UUID()
    var x: Double
    var y: Double
    var collected: Bool = false
}

struct LevelPreset: Identifiable {
    let id: String
    let name: String
    let grid: [[Int]]
    let spawnX: Double
    let spawnY: Double
    let spawnAngle: Double
    let orbs: [(Double, Double)]
}

enum LevelPresets {
    static let all: [LevelPreset] = [
        LevelPreset(
            id: "vault",
            name: "Neon Vault",
            grid: [
                [1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1],
                [1,0,0,0,0,0,2,0,0,0,0,0,0,3,0,1],
                [1,0,2,2,0,0,2,0,3,3,3,0,0,3,0,1],
                [1,0,2,0,0,0,0,0,0,0,3,0,0,0,0,1],
                [1,0,0,0,4,0,0,2,0,0,3,0,4,4,0,1],
                [1,0,0,0,4,0,0,2,0,0,0,0,0,4,0,1],
                [1,2,2,0,0,0,0,2,2,0,0,3,0,0,0,1],
                [1,0,0,0,0,3,0,0,0,0,0,3,0,2,0,1],
                [1,0,3,3,0,3,0,4,4,0,0,0,0,2,0,1],
                [1,0,3,0,0,0,0,4,0,0,2,2,0,2,0,1],
                [1,0,0,0,2,0,0,0,0,0,2,0,0,0,0,1],
                [1,0,4,0,2,0,3,3,0,0,0,0,3,3,0,1],
                [1,0,4,0,0,0,3,0,0,4,0,0,0,3,0,1],
                [1,0,4,4,0,0,0,0,0,4,4,0,0,0,0,1],
                [1,0,0,0,0,2,0,0,0,0,0,0,2,0,0,1],
                [1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1],
            ],
            spawnX: 1.5, spawnY: 1.5, spawnAngle: 0.4,
            orbs: [(4.5, 2.5), (9.5, 3.5), (14.5, 7.5), (6.5, 13.5), (12.5, 12.5)]
        ),
        LevelPreset(
            id: "arena",
            name: "Cyber Arena",
            grid: [
                [3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3],
                [3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,3],
                [3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,3],
                [3,0,0,2,2,0,0,0,0,0,0,4,4,0,0,3],
                [3,0,0,2,0,0,0,0,0,0,0,0,4,0,0,3],
                [3,0,0,0,0,0,1,0,0,1,0,0,0,0,0,3],
                [3,0,0,0,0,1,0,0,0,0,1,0,0,0,0,3],
                [3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,3],
                [3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,3],
                [3,0,0,0,0,1,0,0,0,0,1,0,0,0,0,3],
                [3,0,0,0,0,0,1,0,0,1,0,0,0,0,0,3],
                [3,0,0,4,0,0,0,0,0,0,0,0,2,0,0,3],
                [3,0,0,4,4,0,0,0,0,0,0,2,2,0,0,3],
                [3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,3],
                [3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,3],
                [3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3],
            ],
            spawnX: 2.0, spawnY: 2.0, spawnAngle: 0.78,
            orbs: [(8.0, 8.0), (13.5, 2.5), (2.5, 13.5), (13.5, 13.5)]
        ),
    ]
}

final class RayCastEngine: ObservableObject {
    @Published var grid: [[Int]] = LevelPresets.all[0].grid
    @Published var playerX: Double = LevelPresets.all[0].spawnX
    @Published var playerY: Double = LevelPresets.all[0].spawnY
    @Published var angle: Double = LevelPresets.all[0].spawnAngle
    @Published var orbs: [Orb] = LevelPresets.all[0].orbs.map { Orb(x: $0.0, y: $0.1) }
    @Published var fov: Double = 1.15
    @Published var showMinimap: Bool = true

    var moveForward: Double = 0
    var strafe: Double = 0
    var turnRate: Double = 0

    func load(_ preset: LevelPreset) {
        grid = preset.grid
        playerX = preset.spawnX
        playerY = preset.spawnY
        angle = preset.spawnAngle
        orbs = preset.orbs.map { Orb(x: $0.0, y: $0.1) }
    }

    func update(dt: Double) {
        let clamped = min(dt, 0.05)
        angle += turnRate * clamped * 2.4

        let speed = 3.6 * clamped
        let dx = cos(angle) * moveForward * speed + cos(angle + .pi / 2) * strafe * speed
        let dy = sin(angle) * moveForward * speed + sin(angle + .pi / 2) * strafe * speed

        let margin = 0.22
        let nx = playerX + dx
        let ny = playerY + dy
        if isWalkable(nx + (dx >= 0 ? margin : -margin), playerY) {
            playerX = nx
        }
        if isWalkable(playerX, ny + (dy >= 0 ? margin : -margin)) {
            playerY = ny
        }

        for i in orbs.indices where !orbs[i].collected {
            let ox = orbs[i].x - playerX
            let oy = orbs[i].y - playerY
            if ox * ox + oy * oy < 0.32 {
                orbs[i].collected = true
            }
        }
    }

    func isWalkable(_ x: Double, _ y: Double) -> Bool {
        let gx = Int(floor(x))
        let gy = Int(floor(y))
        guard gy >= 0 && gy < grid.count && gx >= 0 && gx < grid[0].count else { return false }
        return grid[gy][gx] == 0
    }

    func wallColor(material: Int, side: Int, dist: Double, texX: Double) -> Color {
        let shade = max(0.16, 1.0 / (1.0 + dist * dist * 0.06)) * (side == 1 ? 0.76 : 1.0)
        // Procedural stripe/brick modulation
        let stripe = (Int(texX * 8.0) % 2 == 0) ? 1.0 : 0.88
        let s = shade * stripe
        switch material {
        case 1: return Color(red: 0.78 * s, green: 0.30 * s, blue: 0.26 * s) // Brick
        case 2: return Color(red: 0.16 * s, green: 0.78 * s, blue: 0.88 * s) // Cyan circuit
        case 3: return Color(red: 0.56 * s, green: 0.58 * s, blue: 0.68 * s) // Stone
        default: return Color(red: 0.76 * s, green: 0.26 * s, blue: 0.92 * s) // Neon portal
        }
    }
}
