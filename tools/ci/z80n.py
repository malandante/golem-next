"""Z80N (ZX Spectrum Next) instructions for SkoolKit's Z80 simulator.

Only those the tested code uses. Add one here, with its timing, when code
under test starts using it.
"""


def enable(sim):
    """Teach sim (a skoolkit.simulator.Simulator) the Z80N instructions."""
    r = sim.registers

    def add_de_a():
        # ADD DE,A (ED 32): DE += A, unsigned; flags unaffected; 8 T-states
        de = (r[4] * 256 + r[5] + r[0]) & 0xFFFF
        r[4], r[5] = de >> 8, de & 255
        r[15] = (r[15] & 0x80) | ((r[15] + 2) & 0x7F)   # R: two M1 cycles
        r[25] += 8
        r[24] = (r[24] + 2) % 65536

    sim.after_ED[0x32] = add_de_a
    return sim
