import Foundation

public struct SampleProgram: Identifiable {
    public let id: String
    public let name: String
    public let code: String
}

public let samplePrograms: [SampleProgram] = [
    SampleProgram(
        id: "mandelbrot",
        name: "Mandelbrot 64x64",
        code: """
# Fixed-point Mandelbrot fractal rendered to 64x64 MMIO framebuffer (0x10000000)
li s0, 0x10000000   # framebuffer base
li s1, 0            # py = 0
li s2, 64           # size = 64
li s3, 24           # max_iter

row_loop:
  li s4, 0          # px = 0
col_loop:
  # cr = (px - 44) * 12, ci = (py - 32) * 12  (Q8 fixed point)
  addi t0, s4, -44
  li t1, 12
  mul s5, t0, t1    # cr
  addi t0, s1, -32
  mul s6, t0, t1    # ci

  li t2, 0          # zr = 0
  li t3, 0          # zi = 0
  li t4, 0          # iter = 0

iter_loop:
  mul t5, t2, t2    # zr^2
  srai t5, t5, 8
  mul t6, t3, t3    # zi^2
  srai t6, t6, 8
  add a0, t5, t6
  li a1, 1024       # escape radius^2 = 4.0 in Q8
  bge a0, a1, escaped

  # new_zi = (2 * zr * zi >> 8) + ci
  mul a2, t2, t3
  srai a2, a2, 7
  add t3, a2, s6
  # new_zr = zr^2 - zi^2 + cr
  sub t2, t5, t6
  add t2, t2, s5

  addi t4, t4, 1
  blt t4, s3, iter_loop

escaped:
  # Pack ARGB color from iteration count
  li a3, 0xFF000000
  slli a4, t4, 19
  slli a5, t4, 11
  slli a6, t4, 4
  or a3, a3, a4
  or a3, a3, a5
  or a3, a3, a6
  sw a3, 0(s0)
  addi s0, s0, 4

  addi s4, s4, 1
  blt s4, s2, col_loop
  addi s1, s1, 1
  blt s1, s2, row_loop

li a0, 0
li a7, 93
ecall
"""
    ),
    SampleProgram(
        id: "primes",
        name: "Prime Sieve (UART)",
        code: """
# Prints all prime numbers up to 120 via ECALL 1
li s0, 2            # n = 2
li s1, 120          # limit

next_n:
  li t0, 2          # d = 2
check_d:
  mul t1, t0, t0
  blt s0, t1, is_prime
  rem t2, s0, t0
  beq t2, zero, not_prime
  addi t0, t0, 1
  j check_d

is_prime:
  mv a0, s0
  li a7, 1
  ecall

not_prime:
  addi s0, s0, 1
  blt s0, s1, next_n

li a0, 0
li a7, 93
ecall
"""
    ),
    SampleProgram(
        id: "fib",
        name: "Fibonacci (UART)",
        code: """
# First 20 Fibonacci numbers printed via ECALL 1
li t0, 0
li t1, 1
li t2, 20

loop:
  mv a0, t0
  li a7, 1
  ecall
  add t3, t0, t1
  mv t0, t1
  mv t1, t3
  addi t2, t2, -1
  bne t2, zero, loop

li a0, 0
li a7, 93
ecall
"""
    )
]
