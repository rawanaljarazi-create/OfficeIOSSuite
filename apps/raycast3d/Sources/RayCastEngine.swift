import Foundation
import SwiftUI

public struct RayMapPreset: Identifiable {
    public let id: String
    public let name: String
    public let startX: Double
    public let startY: Double
    public let grid: [[Int]]
}

public let rayMapPresets: [RayMapPreset] = [
    RayMapPreset(
        id: "neon",
        name: "Neon Labyrinth",
        startX: 2.5,
        startY: 2.5,
        grid: [
            [1,1,1,1,1,1,1,1,1,1,1,1],
            [1,0,0,0,0,2,0,0,0,0,0,1],
            [1,0,0,0,0,2,0,3,3,0,0,1],
            [1,0,0,4,0,0,0,3,0,0,0,1],
            [1,0,0,4,0,2,0,0,0,4,0,1],
            [1,2,0,0,0,2,2,0,0,4,0,1],
            [1,0,0,3,0,0,0,0,0,0,0,1],
            [1,0,0,3,3,0,4,4,0,2,0,1],
            [1,0,0,0,0,0,4,0,0,2,0,1],
            [1,0,2,0,0,0,0,0,0,0,0,1],
            [1,0,2,0,3,0,0,0,4,0,0,1],
            [1,1,1,1,1,1,1,1,1,1,1,1],
        ]
    ),
    RayMapPreset(
        id: "arena",
        name: "Cyber Arena",
        startX: 6.0,
        startY: 6.0,
        grid: [
            [2,2,2,2,2,2,2,2,2,2,2,2],
            [2,0,0,0,0,0,0,0,0,0,0,2],
            [2,0,3,0,0,0,0,0,0,4,0,2],
            [2,0,0,0,0,1,1,0,0,0,0,2],
            [2,0,0,0,0,0,0,0,0,0,0,2],
            [2,0,0,1,0,0,0,0,1,0,0,2],
            [2,0,0,1,0,0,0,0,1,0,0,2],
            [2,0,0,0,0,0,0,0,0,0,0,2],
            [2,0,0,0,0,1,1,0,0,0,0,2],
            [2,0,4,0,0,0,0,0,0,3,0,2],
            [2,0,0,0,0,0,0,0,0,0,0,2],
            [2,2,2,2,2,2,2,2,2,2,2,2],
        ]
    ),
    RayMapPreset(
        id: "pillars",
        name: "Pillars Hall",
        startX: 1.5,
        startY: 6.0,
        grid: [
            [1,1,1,1,1,1,1,1,1,1,1,1],
            [1,0,0,0,0,0,0,0,0,0,0,1],
            [1,0,2,0,3,0,4,0,3,0,2,1],
            [1,0,0,0,0,0,0,0,0,0,0,1],
            [1,0,3,0,4,0,2,0,4,0,3,1],
            [1,0,0,0,0,0,0,0,0,0,0,1],
            [1,0,0,0,0,0,0,0,0,0,0,1],
            [1,0,3,0,4,0,2,0,4,0,3,1],
            [1,0,0,0,0,0,0,0,0,0,0,1],
            [1,0,2,0,3,0,4,0,3,0,2,1],
            [1,0,0,0,0,0,0,0,0,0,0,1],
            [1,1,1,1,1,1,1,1,1,1,1,1],
        ]
    ),
]

public struct RayHit {
    public let dist: Double
    public let wallType: Int
    public let side: Int
    public let wallX: Double
}

public final class RayCastWorld: ObservableObject {
    @Published public var grid: [[Int]] = rayMapPresets[0].grid
    @Published public var playerX: Double = rayMapPresets[0].startX
    @Published public var playerY: Double = rayMapPresets[0].startY
    @Published public var angle: Double = 0.25
    @Published public var fov: Double = 1.05

    public var moveForward = false
    public var moveBackward = false
    public var turnLeft = false
    public var turnRight = false

    public func load(_ preset: RayMapPreset) {
        grid = preset.grid
        playerX = preset.startX
        playerY = preset.startY
        angle = 0.25
    }

    public func update(dt: Double) {
        let rotSpeed = 2.4 * dt
        let moveSpeed = 3.2 * dt
        if turnLeft { angle -= rotSpeed }
        if turnRight { angle += rotSpeed }

        let dx = cos(angle) * moveSpeed
        let dy = sin(angle) * moveSpeed
        if moveForward { tryMove(dx: dx, dy: dy) }
        if moveBackward { tryMove(dx: -dx, dy: -dy) }
    }

    private func tryMove(dx: Double, dy: Double) {
        let margin = 0.22
        let nx = playerX + dx
        let ny = playerY + dy
        if isWalkable(nx + (dx > 0 ? margin : -margin), playerY) { playerX = nx }
        if isWalkable(playerX, ny + (dy > 0 ? margin : -margin)) { playerY = ny }
    }

    private func isWalkable(_ x: Double, _ y: Double) -> Bool {
        let gx = Int(x), gy = Int(y)
        guard gy >= 0, gy < grid.count, gx >= 0, gx < grid[gy].count else { return false }
        return grid[gy][gx] == 0
    }

    /// Fast DDA raycaster for one screen column.
    public func castRay(rayAngle: Double) -> RayHit {
        let rayDirX = cos(rayAngle)
        let rayDirY = sin(rayAngle)
        var mapX = Int(playerX)
        var mapY = Int(playerY)

        let deltaDistX = abs(rayDirX) < 1e-6 ? 1e6 : abs(1.0 / rayDirX)
        let deltaDistY = abs(rayDirY) < 1e-6 ? 1e6 : abs(1.0 / rayDirY)

        let stepX: Int
        var sideDistX: Double
        if rayDirX < 0 {
            stepX = -1
            sideDistX = (playerX - Double(mapX)) * deltaDistX
        } else {
            stepX = 1
            sideDistX = (Double(mapX) + 1.0 - playerX) * deltaDistX
        }

        let stepY: Int
        var sideDistY: Double
        if rayDirY < 0 {
            stepY = -1
            sideDistY = (playerY - Double(mapY)) * deltaDistY
        } else {
            stepY = 1
            sideDistY = (Double(mapY) + 1.0 - playerY) * deltaDistY
        }

        var hit = 0
        var side = 0
        var steps = 0
        while hit == 0 && steps < 32 {
            steps += 1
            if sideDistX < sideDistY {
                sideDistX += deltaDistX
                mapX += stepX
                side = 0
            } else {
                sideDistY += deltaDistY
                mapY += stepY
                side = 1
            }
            if mapY < 0 || mapY >= grid.count || mapX < 0 || mapX >= grid[0].count {
                hit = 1
                break
            }
            if grid[mapY][mapX] > 0 {
                hit = grid[mapY][mapX]
            }
        }

        let rawDist = max(0.05, side == 0 ? (sideDistX - deltaDistX) : (sideDistY - deltaDistY))
        let perpDist = rawDist * cos(rayAngle - angle)
        var wallX = side == 0 ? (playerY + rawDist * rayDirY) : (playerX + rawDist * rayDirX)
        wallX -= floor(wallX)
        return RayHit(dist: max(0.05, perpDist), wallType: hit, side: side, wallX: wallX)
    }
}
