/**
 * Deliberate hover reveal: the pointer has to stay inside an activation zone
 * and travel across at least two moves before a hidden control appears.
 */
export function createHoverReveal(distance = 8) {
  let moves = 0
  let originX = 0
  let originY = 0

  return {
    reset(): void {
      moves = 0
    },
    move(inside: boolean, x: number, y: number): boolean {
      if (!inside) {
        moves = 0
        return false
      }
      if (moves === 0) {
        originX = x
        originY = y
        moves = 1
        return false
      }
      if (Math.hypot(x - originX, y - originY) < distance) return false
      moves = 0
      return true
    },
  }
}
