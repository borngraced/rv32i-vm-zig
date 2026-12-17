pub const MEMORY_SIZE = 1 << 32;
pub const MEMORY_TYPE = [MEMORY_SIZE]u8;
pub const SP = R.X2; // STACK POINTER REGISTER
pub const LR = R.X1; // LINK REGISTER
pub const ZR = R.X0; // ZERO REGISTER
pub const AddressU32 = u32;
pub const AddressU16 = u32;

pub const PcAddrFormat = enum { Standard, Compressed };
pub const R = enum(u5) {
    X0 = 0,
    X1,
    X2,
    X3,
    X4,
    X5,
    X6,
    X7,
    X8,
    X9,
    X10,
    X11,
    X12,
    X13,
    X14,
    X15,
    X16,
    X17,
    X18,
    X19,
    X20,
    X21,
    X22,
    X23,
    X24,
    X25,
    X26,
    X27,
    X28,
    X29,
    X30,
    X31,

    const Self = @This();
    pub fn isZero(self: Self) bool {
        return self == R.X0;
    }
    pub fn id(self: Self) []const u8 {
        switch (self) {
            R.X0 => return "zero",
            R.X1 => return "ra",
            R.X2 => return "sp",
            R.X3 => return "gp",
            R.X4 => return "tp",
            R.X5 => return "t0",
            R.X6 => return "t1",
            R.X7 => return "t2",
            R.X8 => return "s0",
            R.X9 => return "s1",
            R.X10 => return "a0",
            R.X11 => return "a1",
            R.X12 => return "a2",
            R.X13 => return "a3",
            R.X14 => return "a4",
            R.X15 => return "a5",
            R.X16 => return "a6",
            R.X17 => return "a7",
            R.X18 => return "s2",
            R.X19 => return "s3",
            R.X20 => return "s4",
            R.X21 => return "s5",
            R.X22 => return "s6",
            R.X23 => return "s7",
            R.X24 => return "s8",
            R.X25 => return "s9",
            R.X26 => return "s10",
            R.X27 => return "s11",
            R.X28 => return "t3",
            R.X29 => return "t4",
            R.X30 => return "t5",
            R.X31 => return "t6",
        }
    }
};
