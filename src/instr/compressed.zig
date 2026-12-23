const std = @import("std");
const register = @import("../register.zig");
const emulator = @import("../emulator.zig");
const mod = @import("mod.zig");

const Emulator = emulator.Emulator;
const EmuError = emulator.EmuError;
const PcAddrFormat = mod.PcAddrFormat;

pub const InstrError = error{ InvalidQuadrant, InvalidCompressedFormat, Unimplemented };
pub const Quadrant = enum(u2) {
    Q0,
    Q1,
    Q2,

    fn tryFrom(raw: u5) !Quadrant {
        return switch (raw) {
            0b00 => Quadrant.Q0,
            0b01 => Quadrant.Q1,
            0b10 => Quadrant.Q2,
            else => return InstrError.InvalidQuadrant,
        };
    }
};

pub const Compressed = union(enum) {
    CR: CR,
    CI: CI,
    CSS: CSS,
    CIW: CIW,
    CL: CL,
    CS: CS,
    CA: CA,
    CB: CB,
    CJ: CJ,

    pub const Self = @This();
    pub fn init(_: Emulator, instr: u16) !Self {
        // emu.trace("COMPRESSED INST: {b:0>16}\n", .{instr});
        // emu.trace("COMPRESSED QUADRANT: {d}\n", .{instr & 0b11});
        const quad = try Quadrant.tryFrom(@as(u5, @intCast(instr & 0x3)));
        const cif = (instr >> 13);

        switch (quad) {
            Quadrant.Q0 => {
                return switch (cif) {
                    0x0 => .{ .CIW = @as(CIW, @bitCast(instr)) },
                    0x2 => .{ .CL = @as(CL, @bitCast(instr)) },
                    0x4, 0x6 => .{ .CS = @as(CS, @bitCast(instr)) },
                    else => return InstrError.Unimplemented,
                };
            },
            Quadrant.Q1 => {
                return switch (cif) {
                    0x0 => .{ .CI = @as(CI, @bitCast(instr)) },
                    0x1 => {
                        if (((instr >> 7) & 0x1F) == 0) {
                            return .{ .CJ = @as(CJ, @bitCast(instr)) };
                        } else {
                            return .{ .CI = @as(CI, @bitCast(instr)) };
                        }
                        return InstrError.Unimplemented;
                    },
                    0x2, 0x3 => .{ .CI = @as(CI, @bitCast(instr)) },
                    0x4 => {
                        const bit11_10 = instr >> 10 & 0x3;
                        if ((instr >> 12) & 0x1 == 0 and bit11_10 == 0x3) {
                            return .{ .CA = @as(CA, @bitCast(instr)) };
                        }

                        if (bit11_10 == 0x0 or bit11_10 == 0x1 or bit11_10 == 0x2) {
                            return .{ .CB = @as(CB, @bitCast(instr)) };
                        }

                        return InstrError.Unimplemented;
                    },
                    0x5 => .{ .CJ = @as(CJ, @bitCast(instr)) },
                    0x6, 0x7 => .{ .CB = @as(CB, @bitCast(instr)) },
                    else => InstrError.Unimplemented,
                };
            },
            Quadrant.Q2 => {
                return switch (cif) {
                    0x0, 0x2 => .{ .CI = @as(CI, @bitCast(instr)) }, // LWSP
                    0x4 => .{ .CR = @as(CR, @bitCast(instr)) },
                    0x6 => .{ .CSS = @as(CSS, @bitCast(instr)) },
                    else => InstrError.Unimplemented,
                };
            },
        }
    }

    pub fn execute(self: Self, emu: *Emulator) !void {
        switch (self) {
            Compressed.CJ => |cj| {
                const funct3 = cj.funct3();
                switch (funct3) {
                    0x1 => {
                        const offset = cj.offset();
                        emu.regWrite(register.LR, emu.pc +% 2);
                        emu.pc +%= offset;
                        emu.traceInstr("c.jal {s}, {d}\n", .{ register.LR.id(), offset });
                    },
                    0x5 => {
                        const offset = cj.offset();
                        emu.pc +%= offset;
                        emu.traceInstr("c.j {s}, {d}\n", .{ register.LR.id(), offset });
                    },
                    else => {
                        emu.traceInstr("unhandled CJ instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            Compressed.CR => |i| {
                const funct4 = i.get_funct4();
                const dr = i.get_dr();
                const rs2 = i.get_rs2();
                const signBit = funct4 & 0x1 == 1;
                switch (funct4 >> 1) {
                    0x2 => {},
                    0x4 => {
                        if (!rs2.isZero() and !dr.isZero() and signBit) {
                            emu.regWrite(dr, emu.regRead(dr) + emu.regRead(rs2));
                            emu.traceInstr("c.add {s}, {s}, {s}\n", .{ dr.id(), dr.id(), rs2.id() });
                            emu.advancePc(.Compressed);
                            return;
                        }
                        if (!rs2.isZero() and !dr.isZero() and !signBit) {
                            emu.regWrite(dr, emu.regRead(rs2));
                            emu.traceInstr("c.mv {s}, {s}, {s}\n", .{ dr.id(), register.ZR.id(), rs2.id() });
                            emu.advancePc(.Compressed);
                            return;
                        }
                        if (!dr.isZero() and rs2.isZero() and !signBit) {
                            emu.pc = emu.regRead(dr);
                            emu.traceInstr("c.jr X0, 0({s}) {x:0>4}\n", .{ dr.id(), emu.regRead(dr) });
                            return;
                        }
                        if (!dr.isZero() and signBit and rs2.isZero()) {
                            const t = emu.pc + 2;
                            emu.pc = emu.regRead(dr);
                            emu.regWrite(register.LR, t);
                            emu.traceInstr("c.jalr {s}, ({s})\n", .{ register.ZR.id(), dr.id() });
                            return;
                        }
                        // HINTS:
                        emu.advancePc(.Compressed);
                    },
                    else => {
                        emu.traceInstr("unhandled CR instr: funct3:{}", .{funct4 >> 1});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            Compressed.CA => |i| {
                const funct3 = i.getFunct3();
                const drORsr1 = i.getDRorSR1();
                const sr2 = i.getSR2();
                switch (funct3) {
                    0x4 => {
                        const funct2 = i.getFunct2();
                        switch (funct2) {
                            0x0 => {
                                emu.regWrite(drORsr1, emu.regRead(drORsr1) - emu.regRead(sr2));
                                emu.traceInstr("c.sub {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                emu.advancePc(.Compressed);
                                return;
                            },
                            0x1 => {
                                emu.regWrite(drORsr1, emu.regRead(drORsr1) ^ emu.regRead(sr2));
                                emu.traceInstr("c.xor {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                emu.advancePc(.Compressed);
                                return;
                            },
                            0x2 => {
                                emu.regWrite(drORsr1, emu.regRead(drORsr1) | emu.regRead(sr2));
                                emu.traceInstr("c.or {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                emu.advancePc(.Compressed);
                                return;
                            },
                            0x3 => {
                                emu.regWrite(drORsr1, emu.regRead(drORsr1) & emu.regRead(sr2));
                                emu.traceInstr("c.and {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                emu.advancePc(.Compressed);
                                return;
                            },
                        }
                    },
                    else => {
                        emu.traceInstr("unhandled CA instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            Compressed.CB => |i| {
                const funct3 = i.getFunct3();
                const drORsr1 = i.getDRorSR1();
                switch (funct3) {
                    0x4 => {
                        const funct2 = i.getFunct2();
                        switch (funct2) {
                            0x0, 0x1 => {
                                const shamt = i.getShamt();
                                emu.regWrite(drORsr1, emu.regRead(drORsr1) >> @intCast(shamt));
                                emu.advancePc(.Compressed);
                                emu.traceInstr("c.{s} {s}, {s}, {d}\n", .{ if (funct2 == 0) "srli" else "srai", drORsr1.id(), drORsr1.id(), shamt });
                                return;
                            },
                            0x2 => {
                                const imm = i.getImm();
                                emu.regWrite(drORsr1, emu.regRead(drORsr1) & imm);
                                emu.advancePc(.Compressed);
                                emu.traceInstr("c.andi {s}, {s}, {d}\n", .{ drORsr1.id(), drORsr1.id(), imm });
                                return;
                            },
                            else => {
                                emu.traceInstr("unhandled CB instr: funct3:{} - funct2:{}", .{ funct3, funct2 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x6 => {
                        const cbImm8 = i.getCBImm8();
                        emu.traceInstr("c.beqz {s}, {s}, {d}\n", .{ drORsr1.id(), register.ZR.id(), cbImm8 });
                        if (emu.regRead(drORsr1) == 0) {
                            emu.pc = emu.pc +% cbImm8;
                            return;
                        }
                        emu.advancePc(.Compressed);
                    },
                    0x7 => {
                        const cbImm8 = i.getCBImm8();
                        emu.traceInstr("c.bnez {s}, {s}, {d}\n", .{ drORsr1.id(), register.ZR.id(), cbImm8 });
                        if (emu.regRead(drORsr1) != 0) {
                            emu.pc = emu.pc +% cbImm8;
                            return;
                        }
                        emu.advancePc(.Compressed);
                    },
                    else => {
                        emu.traceInstr("unhandled CB instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            Compressed.CI => |i| {
                const quad = i.getQuad();
                const dr_rs1 = i.getDRorSR1();
                const imm6 = i.getImm6();
                const funct3 = i.getFunct3();
                switch (funct3) {
                    0x0 => {
                        // switch (quad) {}
                        if (!dr_rs1.isZero() and imm6 != 0) {
                            emu.regWrite(dr_rs1, emu.regRead(dr_rs1) + imm6);
                            emu.advancePc(.Compressed);
                            emu.traceInstr("c.addi {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                        }
                        if (imm6 == @backingInt(register.ZR)) {
                            emu.advancePc(.Compressed);
                            emu.traceInstr("c.nop {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                        }
                        // HINTS:
                    },
                    0x2 => {
                        switch (quad) {
                            .Q1 => {
                                if (!dr_rs1.isZero()) {
                                    emu.regWrite(dr_rs1, imm6);
                                    emu.advancePc(.Compressed);
                                    emu.traceInstr("c.li {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                                }
                            },
                            .Q2 => {
                                if (!dr_rs1.isZero()) {
                                    const offset = i.getLWSPOffset();
                                    const data = emu.memRead(emu.regRead(register.SP) +% offset);
                                    emu.regWrite(dr_rs1, data);
                                    emu.advancePc(.Compressed);
                                    emu.traceInstr("c.lwsp {s}, {d}({s})\n", .{ dr_rs1.id(), offset, register.SP.id() });
                                }
                            },
                            else => return,
                        }
                        // HINTS:
                    },
                    0x3 => {
                        if (imm6 != 0) {
                            emu.regWrite(dr_rs1, emu.regRead(register.SP) + imm6 << 4);
                            emu.advancePc(.Compressed);
                            emu.traceInstr("c.addiw {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                            return;
                        }

                        if (dr_rs1 == register.SP) {
                            const addimm6 = i.getADDIimm();
                            if (addimm6 != 0) {
                                emu.regWrite(register.SP, emu.regRead(register.SP) + addimm6);
                                emu.advancePc(.Compressed);
                                emu.traceInstr("c.addi16sp {s}, {s}, {d}\n", .{ dr_rs1.id(), register.SP.id(), addimm6 });
                            }
                            return;
                        }

                        if ((dr_rs1 != register.ZR or dr_rs1 != register.SP) and imm6 != 0) {
                            const imm6_32: u32 = imm6 << 12;
                            var newDR = emu.regRead(dr_rs1);
                            newDR &= 0xFFFFF000;
                            newDR ^= imm6_32;
                            emu.regWrite(dr_rs1, newDR);
                            emu.traceInstr("c.lui {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                            return;
                        }
                    },
                    else => {
                        emu.traceInstr("unhandled CI instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            Compressed.CL => |i| {
                const funct3 = i.getFunct3();
                const imm = i.getImm();
                const sr1 = i.getSR1();
                const dr = i.getDR();
                switch (funct3) {
                    0x2 => {
                        const offset = emu.regRead(sr1) +% imm;
                        emu.regWrite(dr, emu.memRead(offset));
                        emu.traceInstr("c.lw {s}, {d}({s})\n", .{ dr.id(), imm, sr1.id() });
                        emu.advancePc(.Compressed);
                        return;
                    },
                    else => {
                        emu.traceInstr("unhandled CL instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            Compressed.CS => |i| {
                const funct3 = i.get_funct3();
                const rs1 = i.get_rs1();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();
                switch (funct3) {
                    0x2 => {
                        const eAddr = offset +% emu.regRead(rs1);
                        emu.memWrite(eAddr, emu.regRead(rs2));
                        emu.traceInstr("c.sw {s}, {}({s})\n", .{
                            rs2.id(), offset, rs1.id(),
                        });
                        emu.advancePc(.Compressed);
                        return;
                    },
                    else => {
                        emu.traceInstr("unhandled CS instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            Compressed.CSS => |i| {
                const funct3 = i.get_funct3();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();

                if (funct3 == 0x6) {
                    const eAddr = offset +% emu.regRead(register.SP);
                    emu.memWrite(eAddr, emu.regRead(rs2));
                    emu.traceInstr("c.swsp {s}, {}({s})\n", .{
                        rs2.id(), offset, register.SP.id(),
                    });

                    emu.advancePc(.Compressed);
                    return;
                }
            },
            Compressed.CIW => |i| {
                const quad = i.getQuad();
                const funct3 = i.getFunct3();
                const imm = i.getImm();
                const dr = i.getDR();
                switch (quad) {
                    .Q0 => {
                        switch (funct3) {
                            0x0 => {
                                if (imm != 0) {
                                    emu.regWrite(dr, imm + emu.regRead(register.SP));
                                    emu.traceInstr("c.addi4spn {s}, {d}\n", .{ dr.id(), imm });
                                }
                                emu.advancePc(.Compressed);
                                return;
                            },
                            else => {
                                emu.traceInstr("unhandled CIW instr: funct3:{} Quad:{d}", .{ funct3, quad });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    .Q1 => {
                        switch (funct3) {
                            0x0 => {
                                if (imm != 0) {
                                    emu.regWrite(dr, emu.regRead(dr) + imm);
                                    emu.traceInstr("c.addi {s}, {d}\n", .{ dr.id(), imm });
                                }
                                emu.advancePc(.Compressed);
                                return;
                            },
                            else => {
                                emu.traceInstr("unhandled CIW instr: funct3:{} Quad:{d}", .{ funct3, quad });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    else => {
                        emu.traceInstr("unhandled CIW instr: funct3:{} Quad:{d}", .{ funct3, quad });
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
        }
    }
};

// C-Register
pub const CR = packed struct {
    op: u2, // 0b10
    rs2: register.R,
    rd_rs1: register.R,
    funct4: u4,

    const Self = @This();
    pub fn get_funct4(self: Self) u4 {
        return self.funct4;
    }
    pub fn get_rs2(self: Self) register.R {
        return self.rs2;
    }
    pub fn get_dr(self: Self) register.R {
        return self.rd_rs1;
    }
};

// C-Immediate
pub const CI = packed struct {
    op: Quadrant, // 0b10
    imm4_0: u5,
    rd_rs1: register.R,
    imm5: u1,
    funct3: u3,

    const Self = @This();
    pub fn getQuad(self: Self) Quadrant {
        return self.op;
    }
    pub fn getFunct3(self: Self) u5 {
        return self.funct3;
    }
    pub fn getDRorSR1(self: Self) register.R {
        return self.rd_rs1;
    }
    pub fn getImm6(self: Self) u16 {
        var offset: u16 = 0;
        offset |= self.imm5;
        offset <<= 5;
        offset |= self.imm4_0;
        return sext(offset, 6);
    }
    pub fn getADDIimm(self: Self) u16 {
        const bits: u16 = @bitCast(self);
        var offset: u16 = 0;
        offset |= (bits >> 12) & 0x1;
        offset <<= 2;
        offset |= (bits >> 3) & 0x3;
        offset <<= 1;
        offset |= (bits >> 5) & 0x1;
        offset <<= 1;
        offset |= (bits >> 2) & 0x1;
        offset <<= 1;
        offset |= (bits >> 6) & 0x1;
        return sext(offset, 6) << 4;
    }
    pub fn getLWSPOffset(self: Self) u16 {
        const bits: u16 = @bitCast(self);
        var offset: u16 = 0;
        offset |= (bits >> 2) & 0x3;
        offset <<= 1;
        offset |= (bits >> 12) & 0x1;
        offset <<= 3;
        offset |= (bits >> 4) & 0x7;
        offset <<= 2;
        return offset;
    }
};
// C-Stack Relative Store
pub const CSS = packed struct {
    op: u2, // 0b10
    rs2: register.R,
    imm7_6: u2,
    imm5_2: u4,
    funct3: u3,

    const Self = @This();
    pub fn get_funct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn get_offset(self: Self) u16 {
        var offset: u16 = 0;
        offset |= self.imm7_6;
        offset <<= 4;
        offset |= self.imm5_2;
        offset <<= 2;
        return offset;
    }
    pub fn get_rs2(self: Self) register.R {
        return self.rs2;
    }
};
// C-Immediate wide
pub const CIW = packed struct {
    op: u2,
    rd: u3,
    imm3: u1,
    imm2: u1,
    imm9_6: u4,
    imm5_4: u2,
    funct3: u3,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getDR(self: Self) register.R {
        return @bitCast(@as(u5, @intCast(self.rd)));
    }
    pub fn getImm(self: Self) u16 {
        var imm: u16 = 0;
        imm |= self.imm9_6;
        imm <<= 2;
        imm |= self.imm5_4;
        imm <<= 1;
        imm |= self.imm3;
        imm <<= 1;
        imm |= self.imm2;
        imm <<= 2; // scale by 4
        return imm;
    }
    pub fn getQuad(self: Self) Quadrant {
        return @bitCast(self.op);
    }
};

// C-Load
pub const CL = packed struct {
    funct3: u3,
    imm5_3: u3,
    rs1: u3,
    imm2: u1,
    imm6: u1,
    rd: u3,
    op: u2,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getDR(self: Self) register.R {
        return @bitCast(@as(u5, @intCast(self.rd)));
    }
    pub fn getSR1(self: Self) register.R {
        return @bitCast(@as(u5, @intCast(self.rs1)));
    }
    pub fn getImm(self: Self) u16 {
        var imm: u16 = 0;
        imm |= self.imm6;
        imm <<= 3;
        imm |= self.imm5_3;
        imm <<= 1;
        imm |= self.imm2;
        imm <<= 2; // scale by 4
        return imm;
    }
};

// C-Store
pub const CS = packed struct {
    op: u2,
    rs2: u3,
    imm6: u1,
    imm2: u1,
    rs1: u3,
    imm5_3: u3,
    funct3: u3,

    const Self = @This();
    pub fn get_funct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn get_offset(self: Self) u16 {
        var offset: u16 = 0;
        offset |= self.imm6;
        offset <<= 3;
        offset |= self.imm5_3;
        offset <<= 1;
        offset |= self.imm2;
        offset <<= 2;
        return offset;
    }
    pub fn get_rs1(self: Self) register.R {
        return @bitCast(@as(u5, @intCast(self.rs1)));
    }
    pub fn get_rs2(self: Self) register.R {
        return @bitCast(@as(u5, @intCast(self.rs2)));
    }
};

// C-Arithmetic
pub const CA = packed struct {
    op: u2,
    rs2: u3,
    funct2: u2,
    rd_rs1: u3,
    funct6: u6,

    const Self = @This();
    fn bits(self: Self) u16 {
        return @bitCast(self);
    }
    pub fn getSR2(self: Self) register.R {
        return @bitCast(@as(u5, @intCast(self.rs2)));
    }
    pub fn getDRorSR1(self: Self) register.R {
        return @bitCast(@as(u5, @intCast(self.rd_rs1)));
    }
    pub fn getFunct2(self: Self) u2 {
        return self.funct2;
    }
    pub fn getFunct3(self: Self) u3 {
        return @intCast(self.bits() >> 13);
    }
    pub fn getSignBit(self: Self) u1 {
        return (self.bits() >> 12) & 0x1;
    }
};

// C-Branch
pub const CB = packed struct {
    op: u2,
    imm5: u1,
    imm2_1: u2,
    imm7_6: u2,
    rs1: u3,
    imm4_3: u2,
    imm8: u1,
    funct3: u3,

    const Self = @This();
    pub fn getDRorSR1(self: Self) register.R {
        return @bitCast(@as(u5, self.rs1));
    }
    pub fn getShamt(self: Self) u6 {
        const bits: u16 = @bitCast(self);
        var shamt: u16 = 0;
        shamt |= (bits >> 2) & 0x1F;
        shamt <<= 1;
        shamt |= (bits >> 12) & 0x1;
        return @intCast(shamt);
    }
    pub fn getImm(self: Self) u16 {
        const bits: u16 = @bitCast(self);
        var shamt: u16 = 0;
        shamt |= (bits >> 2) & 0x1F;
        shamt <<= 1;
        shamt |= (bits >> 12) & 0x1;
        return sext(@intCast(shamt), 6);
    }
    pub fn getFunct2(self: Self) u2 {
        const bits: u16 = @bitCast(self);
        return @intCast((bits >> 10) & 0x3);
    }
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getCBImm8(self: Self) u16 {
        var offset: u16 = 0;
        offset |= self.imm8;
        offset <<= 2;
        offset |= self.imm7_6;
        offset <<= 1;
        offset |= self.imm5;
        offset <<= 2;
        offset |= self.imm4_3;
        offset <<= 2;
        offset |= self.imm2_1;
        offset <<= 1;
        return sext(offset, 8);
    }
};
// C-Jump
pub const CJ = packed struct {
    opcode: u2,
    imm5: u1,
    imm3_1: u3,
    imm7: u1,
    imm6: u1,
    imm10: u1,
    imm9_8: u2,
    imm4: u1,
    imm11: u1,
    _funct3: u3,

    const Self = @This();
    pub fn funct3(self: Self) u3 {
        return self._funct3;
    }
    pub fn offset(self: Self) u16 {
        var offs: u16 = 0;
        offs |= @as(u16, self.imm11) << 11;
        offs |= @as(u16, self.imm10) << 10;
        offs |= @as(u16, self.imm9_8) << 8;
        offs |= @as(u16, self.imm7) << 7;
        offs |= @as(u16, self.imm6) << 6;
        offs |= @as(u16, self.imm5) << 5;
        offs |= @as(u16, self.imm4) << 4;
        offs |= @as(u16, self.imm3_1) << 1;
        return sext(offs, 12);
    }
};

fn sext(u: u16, comptime bits: u5) u16 {
    return @bitCast(@as(i16, @as(
        @Int(.signed, bits),

        @bitCast(@as(
            @Int(.unsigned, bits),
            @truncate(u),
        )),
    )));
}

test "test_sext_u16" {
    // lui sp, #-1(2 bits = 11)
    const imm: u16 = 0b11;
    const immcast: u16 = sext(imm, 2);
    try std.testing.expectEqual(~@as(u16, 0), immcast);
}
