pub const CSRS = enum(u32) {
    mstatus = 0x300,
    misa = 0x301,
    mie = 0x304,
    mtvec = 0x305,
    mscratch = 0x340,
    mepc = 0x341,
    mtval = 0x343,
    mip = 0x344,
    cycle = 0xC00,
    cycles = 0xC80,
    time = 0xC01,
    ticks = 0xC81,
    instret = 0xC02,
    retiredInst = 0xC82,
    pub fn getInt(self: @This()) u32 {
        return @backingInt(self);
    }
};
