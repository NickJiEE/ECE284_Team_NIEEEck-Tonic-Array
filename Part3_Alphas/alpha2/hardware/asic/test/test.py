# Host model for the 2x2 systolic array: the same command sequence the FPGA has to generate.
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, Timer

NOP, LOAD_W, EXEC, ACC_LO, ACC_HI, CLR, RD_ACC, RD_RELU = range(8)


async def send(dut, cmd, data=0, mode=0, col=0):
    """Present one command on the falling edge; it takes effect on the next rising edge."""
    await FallingEdge(dut.clk)
    dut.ui_in.value = data
    dut.uio_in.value = cmd | (1 << 3) | (mode << 5) | (col << 7)


async def read16(dut, cmd, col):
    value = 0
    for hi in (0, 1):
        await FallingEdge(dut.clk)
        dut.uio_in.value = cmd | (hi << 6) | (col << 7)    # valid = 0: no state change
        await Timer(1, unit="us")
        value |= int(dut.uo_out.value) << (8 * hi)
    return value - 0x10000 if value & 0x8000 else value


async def load_weights(dut, w):
    for c in (1, 0):
        await send(dut, LOAD_W, (w[0][c] & 15) | ((w[1][c] & 15) << 4))


async def run_array(dut, vectors, signed):
    """Stream [a0, a1] vectors through the array and return [psum0, psum1] for each."""
    n = len(vectors)
    out = [[None, None] for _ in range(n)]
    for s in range(n + 2):
        a0 = vectors[s][0] if s < n else 0
        a1 = vectors[s - 1][1] if 0 < s <= n else 0
        await send(dut, EXEC, (a0 & 15) | ((a1 & 15) << 4), mode=signed)
        for col in (0, 1):
            v = s - 1 - col
            if 0 <= v < n:
                out[v][col] = await read16(dut, NOP, col)
    return out


async def accumulate(dut, col, value, shift4=0):
    await send(dut, ACC_LO, value & 0xFF)
    await send(dut, ACC_HI, (value >> 8) & 0xFF, mode=shift4, col=col)


def expected(w, vectors):
    return [[a[0] * w[0][c] + a[1] * w[1][c] for c in (0, 1)] for a in vectors]


async def reset(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="us").start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    for _ in range(5):
        await FallingEdge(dut.clk)
    dut.rst_n.value = 1


@cocotb.test()
async def test_array(dut):
    """Random weights and activations, unsigned and signed, with many zeros."""
    await reset(dut)
    rng = random.Random(284)
    for trial in range(40):
        signed = trial & 1
        w = [[rng.choice([0, rng.randint(-7, 7)]) for _ in range(2)] for _ in range(2)]
        lo, hi = (-8, 7) if signed else (0, 15)
        x = [[rng.choice([0, rng.randint(lo, hi)]) for _ in range(2)] for _ in range(12)]
        await load_weights(dut, w)
        got = await run_array(dut, x, signed)
        assert got == expected(w, x), f"trial {trial}: w={w} x={x} got={got}"


@cocotb.test()
async def test_sfu(dut):
    """Accumulation over several psums, then ReLU."""
    await reset(dut)
    rng = random.Random(1)
    for _ in range(40):
        for col in (0, 1):
            values = [rng.randint(-840, 840) for _ in range(9)]     # 9 kernel positions
            await send(dut, CLR, col=col)
            for v in values:
                await accumulate(dut, col, v)
            await send(dut, NOP)
            assert await read16(dut, RD_ACC, col) == sum(values)
            assert await read16(dut, RD_RELU, col) == max(0, sum(values))


@cocotb.test()
async def test_differential(dut):
    """Part 2 flow: Y0 from two nibble passes, then Yi = Y0 + W * dXi."""
    await reset(dut)
    rng = random.Random(2)
    w = [[3, -7], [-5, 6]]
    await load_weights(dut, w)
    x0 = [[rng.randint(0, 255) for _ in range(2)] for _ in range(8)]
    dx = [[rng.randint(-8, 7) for _ in range(2)] for _ in range(8)]
    p_hi = await run_array(dut, [[a >> 4 for a in v] for v in x0], signed=0)
    p_lo = await run_array(dut, [[a & 15 for a in v] for v in x0], signed=0)
    p_dx = await run_array(dut, dx, signed=1)
    y0_ref = expected(w, x0)
    yi_ref = expected(w, [[a + d for a, d in zip(v, e)] for v, e in zip(x0, dx)])
    for t in range(len(x0)):
        for col in (0, 1):
            await send(dut, CLR, col=col)
            await accumulate(dut, col, p_hi[t][col], shift4=1)
            await accumulate(dut, col, p_lo[t][col])
            await send(dut, NOP)
            assert await read16(dut, RD_ACC, col) == y0_ref[t][col]
            await accumulate(dut, col, p_dx[t][col])
            await send(dut, NOP)
            assert await read16(dut, RD_ACC, col) == yi_ref[t][col]
