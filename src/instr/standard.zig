const std = @import("std");
const register = @import("../register.zig");
const mod = @import("mod.zig");

const print = std.debug.print;
const emulator = @import("../emulator.zig");
const Emulator = emulator.Emulator;
const EmuError = emulator.EmuError;
const PcAddrFormat = mod.PcAddrFormat;
const StandardInstrError = error{InvalidOpcode};
const R = register.R;

pub const Standard = union(enum) {
    Rtype: Rtype, // 0x33,
    Itype: Itype, // 0x3,0x13,0x73
    Stype: Stype, //0x23,
    Btype: Btype, //0x63,
    Utype: Utype, // 0x37,0x17
    Jtype: Jtype, //0x6F,0x67

    const Self = @This();
    pub fn init(instr: u32) !Self {
        const rawOpCode = (instr & 0x7F);
        std.debug.print("opcode {b:0>7}\n", .{rawOpCode});
        return switch (rawOpCode) {
            0x33 => .{ .Rtype = @as(Rtype, @bitCast(instr)) }, // Rtype
            0x13, 0x3, 0x73 => .{ .Itype = @as(Itype, @bitCast(instr)) }, // Itype
            0x23 => .{ .Stype = @as(Stype, @bitCast(instr)) }, // Stype
            0x63 => .{ .Btype = @as(Btype, @bitCast(instr)) }, // Btype
            0x17, 0x37 => .{ .Utype = @as(Utype, @bitCast(instr)) }, // Utype
            0x67, 0x6F => .{ .Jtype = @as(Jtype, @bitCast(instr)) }, // Jtype
            else => return StandardInstrError.InvalidOpcode,
        };
    }

    pub fn execute(self: Self, emu: *Emulator) !void {
        switch (self) {
            Standard.Rtype => |i| {
                const funct7 = i.getFunct7();
                const funct3 = i.getFunct3();
                const rs1 = i.getRs1();
                const rs2 = i.getRs2();
                const rs2Val = emu.regRead(rs1);
                const rs1Val = emu.regRead(rs2);
                const dr = i.getDr();

                switch (funct3) {
                    0x0 => {
                        switch (funct7) {
                            0x0 => {
                                // ADD
                                emu.regWrite(dr, @intCast(@as(i32, @intCast(rs2Val)) + @as(i32, @intCast(rs1Val))));
                                print("add {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            0x20 => {
                                // SUB
                                const result = @as(i32, @intCast(rs1Val)) - @as(i32, @intCast(rs2Val));
                                emu.regWrite(dr, @bitCast(result));
                                print("sub {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x1 => {
                        switch (funct7) {
                            0x0 => {
                                // SLL - Logical Left Shift
                                emu.regWrite(dr, rs1Val << @as(u5, @intCast((rs2Val & 0x1F))));
                                print("sll {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x2 => {
                        switch (funct7) {
                            0x0 => {
                                // SLT
                                const rs1_signed: i32 = @bitCast(rs1Val);
                                const rs2_signed: i32 = @bitCast(rs1Val);
                                if (rs1_signed < rs2_signed) {
                                    emu.regWrite(dr, 1);
                                } else {
                                    emu.regWrite(dr, 0);
                                }
                                print("slt {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x3 => {
                        switch (funct7) {
                            0x0 => {
                                // SLTU
                                if (rs1Val < rs2Val) {
                                    emu.regWrite(dr, 1);
                                } else {
                                    emu.regWrite(dr, 0);
                                }
                                print("sltu {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x4 => {
                        switch (funct7) {
                            0x0 => {
                                // XOR - Exclusive OR
                                emu.regWrite(dr, rs1Val ^ rs2Val);
                                print("xor {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x5 => {
                        switch (funct7) {
                            0x0, 0x20 => {
                                // SRL - Logical Right Shift
                                // SRA - Arithmetic Right Shift
                                emu.regWrite(dr, rs1Val >> @as(u5, @intCast((rs2Val & 0x1F))));
                                print("{s} {s},{d},{d}\n", .{ if (funct7 == 0x20) "sra" else "srl", dr.id(), rs2Val, rs1Val });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x6 => {
                        switch (funct7) {
                            0x0 => {
                                emu.regWrite(dr, rs1Val | rs2Val);
                                print("or {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x7 => {
                        switch (funct7) {
                            0x0 => {
                                // AND
                                emu.regWrite(dr, rs2Val & rs1Val);
                                print("and {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                }
                emu.advancePc(PcAddrFormat.Standard);
            },
            Standard.Itype => |i| {
                const funct7 = i.getFunct7();
                const funct3 = i.getFunct3();
                const dr = i.getDr();
                const sr1 = i.getSr1();
                const offsetOrImm = i.getOffset();
                const sr1Value = emu.regRead(sr1);
                switch (i.getOpcode()) {
                    0x3 => {
                        const val = emu.memRead(sr1Value +% offsetOrImm);
                        switch (funct3) {
                            0x0 => {
                                // LB = Load Byte.
                                emu.regWrite(dr, sext(val & 0xFF, 8));
                                print("lb {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x1 => {
                                // LH = Load Halfword
                                emu.regWrite(dr, sext(val & 0xFFFF, 16));
                                print("lh {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x2 => {
                                // LW = Load Word
                                emu.regWrite(dr, val);
                                print("lw {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x3 => {
                                // LBU = Load Byte Unsigned.
                                emu.regWrite(dr, val & 0xFF);
                                print("lbu {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x4 => {
                                // LHU = Load Byte Unsigned.
                                emu.regWrite(dr, val & 0xFFFF);
                                print("lhu {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x67 => {
                        const jaddr = (emu.regRead(sr1) +% offsetOrImm) & ~@as(u32, 1);
                        const oldPC = emu.pc + 4;
                        emu.regWrite(dr, oldPC);
                        emu.pc = jaddr;
                        print("jalr 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, sr1.id(), offsetOrImm });
                        return;
                    },
                    0x13 => {
                        switch (funct3) {
                            0x0 => {
                                emu.regWrite(dr, offsetOrImm +% sr1Value);
                                print("addi {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x1 => {
                                emu.regWrite(dr, sr1Value << @as(u5, @intCast((offsetOrImm & 0x1F))));
                                print("slli {s},{s},{}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x2 => {
                                const rs1_signed: i32 = @bitCast(sr1Value);
                                const offset_signed: i32 = @bitCast(offsetOrImm);
                                if (rs1_signed < offset_signed) {
                                    emu.regWrite(dr, 1);
                                } else {
                                    emu.regWrite(dr, 0);
                                }
                                print("slti {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x3 => {
                                if (sr1Value < offsetOrImm) {
                                    emu.regWrite(dr, 1);
                                } else {
                                    emu.regWrite(dr, 0);
                                }
                                print("sltui {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x4 => {
                                emu.regWrite(dr, offsetOrImm ^ sr1Value);
                                print("xori {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x5 => {
                                // SRLI = Logical Right Shift Immediate
                                // SRAI = Arithmetic Right Shift Immediate
                                emu.regWrite(dr, sr1Value >> @as(u5, @intCast((offsetOrImm & 0x1F))));
                                print("{s} {s},{s},{d}\n", .{ if (offsetOrImm == 0x20) "srai" else "srli", dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x6 => {
                                emu.regWrite(dr, offsetOrImm | sr1Value);
                                print("ori {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x7 => {
                                emu.regWrite(dr, sr1Value & offsetOrImm);
                                print("andi {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                        }
                    },
                    0x73 => {
                        switch (funct7) {
                            0x0 => {
                                // ecall
                                const callCode = emu.regRead(R.X17);
                                switch (callCode) {
                                    10 => {
                                        // exit call
                                        const status_code = emu.regRead(R.X0);
                                        print("ECALL code:{d}, status:{d}\n", .{ callCode, status_code });
                                        std.process.exit(@intCast(status_code));
                                    },
                                    4 => {
                                        const D = packed struct {
                                            b3: u8,
                                            b2: u8,
                                            b1: u8,
                                            b0: u8,
                                        };
                                        // print 0 terminated string
                                        const base_addr = emu.regRead(R.X10);
                                        var count: u32 = 0;

                                        while (true) {
                                            const d: D = @bitCast(emu.memRead(base_addr + count));
                                            // TODO: print to stdout not stderr
                                            print("{c}", .{d.b3});
                                            print("{c}", .{d.b2});
                                            print("{c}", .{d.b1});
                                            print("{c}", .{d.b0});
                                            if (d.b0 == 0 or d.b1 == 0 or d.b2 == 0 or d.b3 == 0) {
                                                break;
                                            }
                                            count += 4;
                                        }
                                        print("\n", .{});

                                        emu.advancePc(PcAddrFormat.Standard);
                                        print("ECALL code:{d}, base_addr:{d}\n", .{ callCode, base_addr });
                                        return;
                                    },
                                    else => {
                                        print("Unrecognized call_code :{}\n", .{callCode});
                                        return;
                                    },
                                }
                                return;
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    else => {
                        std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                        return EmuError.UnhandledInstruction;
                    },
                }
                emu.advancePc(PcAddrFormat.Standard);
            },
            Standard.Stype => |i| {
                const funct3 = i.getFunct3();
                const sr1 = i.getSr1();
                const sr2 = i.getSr2();
                const offset = i.getImm12();
                const addr = emu.regRead(sr1) +% offset;
                const value = emu.regRead(sr2);

                switch (funct3) {
                    0x0 => {
                        // SB - Store Byte
                        emu.memWrite(addr, value & 0xFF);
                        print("sb {s}, {s}, 0x{x:0>4}(0x{x:0>4})\n", .{
                            sr2.id(),
                            sr1.id(),
                            addr,
                            offset,
                        });
                    },
                    0x1 => {
                        // SH - Store HalfWord
                        emu.memWrite(addr, value & 0xFFFF);
                        print("sh {s}, {s}, 0x{x:0>4}(0x{x:0>4})\n", .{
                            sr2.id(),
                            sr1.id(),
                            addr,
                            offset,
                        });
                    },
                    0x2 => {
                        // SW - Store Word
                        emu.memWrite(addr, value);
                        print("sw {s}, {d}({s})\n", .{
                            sr2.id(),
                            @as(i32, @bitCast(offset)),
                            sr1.id(),
                        });
                    },
                    else => {
                        std.debug.print("unhandled: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
                emu.advancePc(PcAddrFormat.Standard);
            },
            Standard.Btype => |i| {
                const funct3 = i.getFunct3();
                const sr1 = i.getSr1();
                const sr2 = i.getSr2();
                const offset = i.getOffset();
                const sr1Val = @as(i64, emu.regRead(sr1));
                const sr2Val = @as(i64, emu.regRead(sr2));

                switch (funct3) {
                    0x0 => {
                        if (sr1Val == sr2Val) {
                            // BEQ - branch eqaul
                            emu.pc +%= offset;
                            print("beq {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        emu.advancePc(PcAddrFormat.Standard);
                    },
                    0x1 => {
                        if (sr1Val != sr2Val) {
                            // BNE - branch not equal
                            emu.pc +%= offset;
                            print("bne {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        emu.advancePc(PcAddrFormat.Standard);
                    },
                    0x4 => {
                        if (sr1Val < sr2Val) {
                            // BLT - branch less than
                            emu.pc +%= offset;
                            print("blt {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        emu.advancePc(PcAddrFormat.Standard);
                    },
                    0x5 => {
                        if (sr1Val >= sr2Val) {
                            // BGE - branch greater or equal
                            emu.pc +%= offset;
                            print("bge {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        emu.advancePc(PcAddrFormat.Standard);
                    },
                    0x6 => {
                        if (emu.regRead(sr1) < emu.regRead(sr2)) {
                            // BLTU - branch less than unsigned
                            emu.pc +%= offset;
                            print("bltu {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        emu.advancePc(PcAddrFormat.Standard);
                    },
                    0x7 => {
                        if (emu.regRead(sr1) < emu.regRead(sr2)) {
                            // BGEU - brnach greater than unsigned
                            emu.pc +%= offset;
                            print("bgeu {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        emu.advancePc(PcAddrFormat.Standard);
                    },
                    else => {
                        std.debug.print("unhandled: funct3:{}", .{funct3});
                        emu.advancePc(PcAddrFormat.Standard);
                        return EmuError.UnhandledInstruction;
                    },
                }
                // return; : compiler should emit warning about unreachable return right.
            },
            Standard.Jtype => |i| {
                const dr = i.getDr();
                const offset = sext(i.getOffset(), 20) << 1;
                emu.regWrite(dr, emu.pc + 4);
                emu.pc +%= offset;
                print("jal {s}, {d}\n", .{ dr.id(), offset });
            },
            Standard.Utype => |i| {
                const dr = i.getDr();
                if (i.isAUIPC()) {
                    const imm20 = i.getImm20(true);
                    emu.regWrite(dr, imm20 +% emu.pc);
                    print("auipc {s}, 0x:{x:0>4}\n", .{ dr.id(), imm20 });
                } else {
                    // LUI
                    const imm20 = i.getImm20(false);
                    emu.regWrite(dr, imm20);
                    print("lui {s}, 0x:{x:0>4}\n", .{ dr.id(), imm20 });
                }

                emu.advancePc(PcAddrFormat.Standard);
            },
        }
        return;
    }
};

const Rtype = packed struct {
    opcode: u7,
    rd: R,
    funct3: u3,
    rs1: R,
    rs2: R,
    funct7: u7,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getFunct7(self: Self) u7 {
        return self.funct7;
    }
    pub fn getRs1(self: Self) R {
        return self.rs1;
    }
    pub fn getRs2(self: Self) R {
        return self.rs2;
    }
    pub fn getDr(self: Self) R {
        return self.rd;
    }
};

const Itype = packed struct {
    opcode: u7,
    rd: R,
    funct3: u3,
    rs1: R,
    imm11_0: u12,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getDr(self: Self) R {
        return self.rd;
    }
    pub fn getSr1(self: Self) R {
        return self.rs1;
    }
    pub fn getOffset(self: Self) u32 {
        // return @as(u32, self.imm11_0) << 20;
        return sext(@as(u32, self.imm11_0), 12);
    }
    pub fn getFunct7(self: Self) u32 {
        return @as(u32, self.imm11_0);
    }
    pub fn isJALR(self: Self) u32 {
        return self.opcode == 0x67;
    }
    pub fn getOpcode(self: Self) u7 {
        return self.opcode;
    }
};

const Stype = packed struct {
    opcode: u7,
    imm4_0: u5,
    funct3: u3,
    rs1: R,
    rs2: R,
    imm11_5: u7,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getSr1(self: Self) R {
        return self.rs1;
    }
    pub fn getSr2(self: Self) R {
        return self.rs2;
    }
    pub fn getImm12(self: Self) u32 {
        var imm: u32 = 0;
        imm |= self.imm11_5;
        imm <<= 5;
        imm |= self.imm4_0;
        return sext(imm, 12);
    }
};

const Btype = packed struct {
    opcode: u7,
    imm11: u1,
    imm4_1: u4,
    funct3: u3,
    rs1: R,
    rs2: R,
    imm10_5: u6,
    imm12: u1,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getSr1(self: Self) R {
        return self.rs1;
    }
    pub fn getSr2(self: Self) R {
        return self.rs2;
    }
    pub fn getOffset(self: Self) u32 {
        var offset: u32 = 0;
        offset |= self.imm12;
        offset <<= 1;
        offset |= self.imm11;
        offset <<= 6;
        offset |= self.imm10_5;
        offset <<= 4;
        offset |= self.imm4_1;
        offset <<= 1;

        return sext(offset, 12);
    }
};

const Utype = packed struct {
    opcode: u7,
    rd: R,
    imm31_12: u20,

    const Self = @This();
    pub fn getDr(self: Self) R {
        return self.rd;
    }
    pub fn getImm20(self: Self, shift: bool) u32 {
        if (shift) return sext(self.imm31_12 << 12, 20);
        return sext(self.imm31_12, 20);
    }
    pub fn isAUIPC(self: Self) bool {
        return self.opcode == 0x17;
    }
};

const Jtype = packed struct {
    opcode: u7,
    rd: R,
    imm19_12: u8,
    imm11: u1,
    imm10_1: u10,
    imm20: u1,

    const Self = @This();

    pub fn getDr(self: Self) R {
        return self.rd;
    }

    pub fn getOffset(self: Self) u32 {
        var offset: u32 = 0;
        offset |= self.imm20;
        offset <<= 8;
        offset |= self.imm19_12;
        offset <<= 1;
        offset |= self.imm11;
        offset <<= 10;
        offset |= self.imm10_1;
        // offset <<= 1;
        return offset;
    }
};

// ADDI r2, r2, #-4;
// fn sext(val: u32, bit_count: u16) u32 {
//     const setbit: u16 = 0x1;
//     const b: u32 = val >> @intCast(bit_count - setbit);

//     if ((b & setbit) == setbit) {
//         return val | (~@as(u32, 0) << @intCast(bit_count));
//     }

//     return val;
// }

// ref: baer_with_a_beer
pub fn sext(u: u32, comptime bits: u5) u32 {
    return @bitCast(@as(i32, @as(
        @Int(.signed, bits),

        @bitCast(@as(
            @Int(.unsigned, bits),
            @truncate(u),
        )),
    )));
}

test "test_sext_32" {
    // lui sp, #-1(2 bits = 11)
    const imm: u32 = 0b11;
    const immcast: u32 = sext(imm, 2);
    try std.testing.expectEqual(~@as(u32, 0), immcast);
}

test "test_sext_idiomatic" {
    // lui sp, #-1(2 bits = 11)
    const imm: u32 = 0b11;
    const immcast: u32 = sext(imm, 2);
    // print("{b}", .{immcast});
    try std.testing.expectEqual(~@as(u32, 0), immcast);
}

test "store word" {
    var store: [4]u8 = .{ 0, 0, 0, 0 };
    const data: u32 = 3275;

    store[0] = @as(u8, data & 0xFF);
    store[1] = @as(u8, (data >> 8) & 0xFF);
    store[2] = @as(u8, (data >> 16) & 0xFF);
    store[3] = @as(u8, (data >> 24) & 0xFF);

    //load
    var val: u32 = store[3];
    val <<= 8;
    val |= store[2];
    val <<= 8;
    val |= store[1];
    val <<= 8;
    val |= store[0];

    try std.testing.expectEqual(data, val);
}

test "off_last_low_bit" {
    const bits: u32 = 0b111101;
    try std.testing.expectEqual(0b111100, bits & ~@as(u32, 1));
}

test "concacenate_bits" {
    const instr: u32 = 0b11111100111001111101110011100011;
    const expected: u32 = 0b111111101100;
    var offset = instr >> 31; // bit 12
    offset <<= 1;
    offset |= (instr >> 7) & 0x1; // bit 11
    offset <<= 6;
    offset |= (instr >> 25) & 0x3F; // bits 10:5
    offset <<= 4;
    offset |= (instr >> 8) & 0xF; // bits 4:1
    try std.testing.expectEqual(expected, offset);
}

// test "signed_comparison" {
//     const a: u32 = @as(u32, sext(0b11, 2));
//     const c: i64 = @truncate(@as(i64, a));
//     const b: u32 = 40;

//     try std.testing.expect(!(b > a));
//     try std.testing.expect(b > c);
// }

// test "auto_arithmetic_right_shift" {
//     const a = -5;

//     const result = a >> 2;
//     print("result: {d}\n", .{result});
// }
