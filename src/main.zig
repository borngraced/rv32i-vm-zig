const std = @import("std");
const Io = std.Io;
const print = std.debug.print;

const ci = @import("instr/compressed.zig");
const si = @import("instr/standard.zig");
const cst = @import("constant.zig");
const PcAddrFormat = cst.PcAddrFormat;
const Instruction = cst.Instruction;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var args = init.minimal.args.iterate();
    _ = args.next();
    const path = args.next() orelse @panic("cannot find program bin");

    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    var emulator = try Emulator.init(alloc, io, path);

    while (emulator.state == .Running) {
        const instr = emulator.fetch();
        try emulator.decodeExecute(instr);
        try std.Io.sleep(io, .fromMilliseconds(40), .awake);
    }
}

const State = union(enum) { Running, Halt, Trap: []u8 };
const EmuError = error{UnhandledInstruction};

const Emulator = struct {
    pc: u32,
    state: State,
    register: [32]u32,
    memory: []u8,

    const Self = @This();

    fn init(alloc: std.mem.Allocator, io: Io, path: []const u8) !Self {
        print("path: {s}\n", .{path});
        const file = try std.Io.Dir.cwd().openFile(io, path, .{ .mode = .read_only });
        defer file.close(io);

        const file_len = try file.length(io);
        var file_reader = file.reader(io, &.{});
        const reader = &file_reader.interface;
        const mem = try reader.readAllocShort(alloc, file_len);

        const p_memory = try alloc.alloc(u8, cst.MEMORY_SIZE);
        @memcpy(p_memory[0..file_len], mem);

        print("Program Loaded. PC=(0x0). Length=(0x{x:0>4})\n", .{file_len});
        return .{ .pc = 0, .state = .Running, .memory = p_memory, .register = undefined };
    }

    fn advancePc(self: *Self, by: cst.PcAddrFormat) void {
        const size: u8 = switch (by) {
            cst.PcAddrFormat.Standard => 4,
            cst.PcAddrFormat.Compressed => 2,
        };

        self.pc +%= size;
    }

    fn fetch(self: Self) Instruction {
        const instr = self.memReadU16(self.pc);
        const STANDARD_QUANDRANT = 0b11;
        if (instr & 0b11 != STANDARD_QUANDRANT) {
            print("0x{x:0>2}\n", .{instr});
            return .{ .Compressed = instr };
        }

        const instr32 = self.memRead(self.pc);
        print("0x{x:0>4}\n", .{instr32});
        return .{ .Standard = instr32 };
    }

    fn regRead(self: Self, reg: cst.R) u32 {
        if (reg.isZero()) return 0;
        return self.register[@backingInt(reg)];
    }

    fn regWrite(self: *Self, reg: cst.R, value: u32) void {
        if (reg.isZero()) return;
        self.register[@backingInt(reg)] = value;
    }

    fn decodeExecute(self: *Self, instr: Instruction) !void {
        switch (instr) {
            Instruction.Standard => |i| try self.decodeExecuteSInstr(i),
            Instruction.Compressed => |i| try self.DecodeExecuteCInstr(i),
        }
    }

    fn decodeExecuteSInstr(self: *Self, raw: u32) !void {
        const instr = try si.Standard.tryFrom(raw); // 0b1111111

        switch (instr) {
            si.Standard.Rtype => |i| {
                const funct7 = i.getFunct7();
                const funct3 = i.getFunct3();
                const rs1 = i.getRs1();
                const rs2 = i.getRs2();
                const rs2Val = self.regRead(rs1);
                const rs1Val = self.regRead(rs2);
                const dr = i.getDr();

                switch (funct3) {
                    0x0 => {
                        switch (funct7) {
                            0x0 => {
                                // ADD
                                self.regWrite(dr, @intCast(@as(i32, @intCast(rs2Val)) + @as(i32, @intCast(rs1Val))));
                                print("add {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            0x20 => {
                                // SUB
                                const result = @as(i32, @intCast(rs1Val)) - @as(i32, @intCast(rs2Val));
                                self.regWrite(dr, @bitCast(result));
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
                                self.regWrite(dr, rs1Val << @as(u5, @intCast((rs2Val & 0x1F))));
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
                                    self.regWrite(dr, 1);
                                } else {
                                    self.regWrite(dr, 0);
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
                                    self.regWrite(dr, 1);
                                } else {
                                    self.regWrite(dr, 0);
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
                                self.regWrite(dr, rs1Val ^ rs2Val);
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
                                self.regWrite(dr, rs1Val >> @as(u5, @intCast((rs2Val & 0x1F))));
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
                                self.regWrite(dr, rs1Val | rs2Val);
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
                                self.regWrite(dr, rs2Val & rs1Val);
                                print("and {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                }
                self.advancePc(PcAddrFormat.Standard);
            },
            si.Standard.Itype => |i| {
                const funct7 = i.getFunct7();
                const funct3 = i.getFunct3();
                const dr = i.getDr();
                const sr1 = i.getSr1();
                const offsetOrImm = i.getOffset();
                const sr1Value = self.regRead(sr1);
                switch (i.getOpcode()) {
                    0x3 => {
                        const val = self.memRead(sr1Value +% offsetOrImm);
                        switch (funct3) {
                            0x0 => {
                                // LB = Load Byte.
                                self.regWrite(dr, si.sext(val & 0xFF, 8));
                                print("lb {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x1 => {
                                // LH = Load Halfword
                                self.regWrite(dr, si.sext(val & 0xFFFF, 16));
                                print("lh {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x2 => {
                                // LW = Load Word
                                self.regWrite(dr, val);
                                print("lw {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x3 => {
                                // LBU = Load Byte Unsigned.
                                self.regWrite(dr, val & 0xFF);
                                print("lbu {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x4 => {
                                // LHU = Load Byte Unsigned.
                                self.regWrite(dr, val & 0xFFFF);
                                print("lhu {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            else => {
                                std.debug.print("unhandled: funct3:{} - funct7:{}", .{ funct3, funct7 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x67 => {
                        const jaddr = (self.regRead(sr1) +% offsetOrImm) & ~@as(u32, 1);
                        const oldPC = self.pc + 4;
                        self.regWrite(dr, oldPC);
                        self.pc = jaddr;
                        print("jalr 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, sr1.id(), offsetOrImm });
                        return;
                    },
                    0x13 => {
                        switch (funct3) {
                            0x0 => {
                                self.regWrite(dr, offsetOrImm +% sr1Value);
                                print("addi {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x1 => {
                                self.regWrite(dr, sr1Value << @as(u5, @intCast((offsetOrImm & 0x1F))));
                                print("slli {s},{s},{}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x2 => {
                                const rs1_signed: i32 = @bitCast(sr1Value);
                                const offset_signed: i32 = @bitCast(offsetOrImm);
                                if (rs1_signed < offset_signed) {
                                    self.regWrite(dr, 1);
                                } else {
                                    self.regWrite(dr, 0);
                                }
                                print("slti {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x3 => {
                                if (sr1Value < offsetOrImm) {
                                    self.regWrite(dr, 1);
                                } else {
                                    self.regWrite(dr, 0);
                                }
                                print("sltui {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x4 => {
                                self.regWrite(dr, offsetOrImm ^ sr1Value);
                                print("xori {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x5 => {
                                // SRLI = Logical Right Shift Immediate
                                // SRAI = Arithmetic Right Shift Immediate
                                self.regWrite(dr, sr1Value >> @as(u5, @intCast((offsetOrImm & 0x1F))));
                                print("{s} {s},{s},{d}\n", .{ if (offsetOrImm == 0x20) "srai" else "srli", dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x6 => {
                                self.regWrite(dr, offsetOrImm | sr1Value);
                                print("ori {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x7 => {
                                self.regWrite(dr, sr1Value & offsetOrImm);
                                print("andi {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                        }
                    },
                    0x73 => {
                        switch (funct7) {
                            0x0 => {
                                // ecall
                                const callCode = self.regRead(cst.R.X17);
                                switch (callCode) {
                                    10 => {
                                        // exit call
                                        const status_code = self.regRead(cst.R.X0);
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
                                        const base_addr = self.regRead(cst.R.X10);
                                        var count: u32 = 0;

                                        while (true) {
                                            const d: D = @bitCast(self.memRead(base_addr + count));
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

                                        self.advancePc(cst.PcAddrFormat.Standard);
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
                self.advancePc(cst.PcAddrFormat.Standard);
            },
            si.Standard.Stype => |i| {
                const funct3 = i.getFunct3();
                const sr1 = i.getSr1();
                const sr2 = i.getSr2();
                const offset = i.getImm12();
                const addr = self.regRead(sr1) +% offset;
                const value = self.regRead(sr2);

                switch (funct3) {
                    0x0 => {
                        // SB - Store Byte
                        self.memWrite(addr, value & 0xFF);
                        print("sb {s}, {s}, 0x{x:0>4}(0x{x:0>4})\n", .{
                            sr2.id(),
                            sr1.id(),
                            addr,
                            offset,
                        });
                    },
                    0x1 => {
                        // SH - Store HalfWord
                        self.memWrite(addr, value & 0xFFFF);
                        print("sh {s}, {s}, 0x{x:0>4}(0x{x:0>4})\n", .{
                            sr2.id(),
                            sr1.id(),
                            addr,
                            offset,
                        });
                    },
                    0x2 => {
                        // SW - Store Word
                        self.memWrite(addr, value);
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
                self.advancePc(cst.PcAddrFormat.Standard);
            },
            si.Standard.Btype => |i| {
                const funct3 = i.getFunct3();
                const sr1 = i.getSr1();
                const sr2 = i.getSr2();
                const offset = i.getOffset();
                const sr1Val = @as(i64, self.regRead(sr1));
                const sr2Val = @as(i64, self.regRead(sr2));

                switch (funct3) {
                    0x0 => {
                        if (sr1Val == sr2Val) {
                            // BEQ - branch eqaul
                            self.pc +%= offset;
                            print("beq {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        self.advancePc(cst.PcAddrFormat.Standard);
                    },
                    0x1 => {
                        if (sr1Val != sr2Val) {
                            // BNE - branch not equal
                            self.pc +%= offset;
                            print("bne {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        self.advancePc(cst.PcAddrFormat.Standard);
                    },
                    0x4 => {
                        if (sr1Val < sr2Val) {
                            // BLT - branch less than
                            self.pc +%= offset;
                            print("blt {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        self.advancePc(cst.PcAddrFormat.Standard);
                    },
                    0x5 => {
                        if (sr1Val >= sr2Val) {
                            // BGE - branch greater or equal
                            self.pc +%= offset;
                            print("bge {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        self.advancePc(cst.PcAddrFormat.Standard);
                    },
                    0x6 => {
                        if (self.regRead(sr1) < self.regRead(sr2)) {
                            // BLTU - branch less than unsigned
                            self.pc +%= offset;
                            print("bltu {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        self.advancePc(cst.PcAddrFormat.Standard);
                    },
                    0x7 => {
                        if (self.regRead(sr1) < self.regRead(sr2)) {
                            // BGEU - brnach greater than unsigned
                            self.pc +%= offset;
                            print("bgeu {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                        self.advancePc(cst.PcAddrFormat.Standard);
                    },
                    else => {
                        std.debug.print("unhandled: funct3:{}", .{funct3});
                        self.advancePc(cst.PcAddrFormat.Standard);
                        return EmuError.UnhandledInstruction;
                    },
                }
                // return; : compiler should emit warning about unreachable return right.
            },
            si.Standard.Jtype => |i| {
                const dr = i.getDr();
                const offset = si.sext(i.getOffset(), 20) << 1;
                self.regWrite(dr, self.pc + 4);
                self.pc +%= offset;
                print("jal {s}, {d}\n", .{ dr.id(), offset });
            },
            si.Standard.Utype => |i| {
                const dr = i.getDr();
                if (i.isAUIPC()) {
                    const imm20 = i.getImm20(true);
                    self.regWrite(dr, imm20 +% self.pc);
                    print("auipc {s}, 0x:{x:0>4}\n", .{ dr.id(), imm20 });
                } else {
                    // LUI
                    const imm20 = i.getImm20(false);
                    self.regWrite(dr, imm20);
                    print("lui {s}, 0x:{x:0>4}\n", .{ dr.id(), imm20 });
                }

                self.advancePc(cst.PcAddrFormat.Standard);
            },
        }
        return;
    }

    fn DecodeExecuteCInstr(self: *Self, instr: u16) !void {
        const c_instr = try ci.Compressed.tryFrom(instr);

        switch (c_instr) {
            ci.Compressed.CJ => |cj| {
                const funct3 = cj.funct3();
                switch (funct3) {
                    0x1 => {
                        const offset = cj.offset();
                        self.regWrite(cst.LR, self.pc +% 2);
                        self.pc +%= offset;
                        print("c.jal {s}, {d}\n", .{ cst.LR.id(), offset });
                    },
                    0x5 => {
                        const offset = cj.offset();
                        self.pc +%= offset;
                        print("c.j {s}, {d}\n", .{ cst.LR.id(), offset });
                    },
                    else => {
                        print("unhandled CJ instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            ci.Compressed.CR => |i| {
                const funct4 = i.get_funct4();
                const dr = i.get_dr();
                const rs2 = i.get_rs2();
                const signBit = funct4 & 0x1 == 1;
                switch (funct4 >> 1) {
                    0x2 => {},
                    0x4 => {
                        if (!rs2.isZero() and !dr.isZero() and signBit) {
                            self.regWrite(dr, self.regRead(dr) + self.regRead(rs2));
                            print("c.add {s}, {s}, {s}\n", .{ dr.id(), dr.id(), rs2.id() });
                            self.advancePc(.Compressed);
                            return;
                        }
                        if (!rs2.isZero() and !dr.isZero() and !signBit) {
                            self.regWrite(dr, self.regRead(rs2));
                            print("c.mv {s}, {s}, {s}\n", .{ dr.id(), cst.ZR.id(), rs2.id() });
                            self.advancePc(.Compressed);
                            return;
                        }
                        if (!dr.isZero() and rs2.isZero() and !signBit) {
                            self.pc = self.regRead(dr);
                            print("c.jr X0, 0({s}) {x:0>4}\n", .{ dr.id(), self.regRead(dr) });
                            return;
                        }
                        if (!dr.isZero() and signBit and rs2.isZero()) {
                            const t = self.pc + 2;
                            self.pc = self.regRead(dr);
                            self.regWrite(cst.LR, t);
                            print("c.jalr {s}, ({s})\n", .{ cst.ZR.id(), dr.id() });
                            return;
                        }

                        self.advancePc(.Compressed);

                        // HINTS:
                    },
                    else => {
                        std.debug.print("unhandled CR instr: funct3:{}", .{funct4 >> 1});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            ci.Compressed.CA => |i| {
                const funct3 = i.getFunct3();
                const drORsr1 = i.getDRorSR1();
                const sr2 = i.getSR2();
                switch (funct3) {
                    0x4 => {
                        const funct2 = i.getFunct2();
                        switch (funct2) {
                            0x0 => {
                                self.regWrite(drORsr1, self.regRead(drORsr1) - self.regRead(sr2));
                                print("c.sub {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                self.advancePc(.Compressed);
                                return;
                            },
                            0x1 => {
                                self.regWrite(drORsr1, self.regRead(drORsr1) ^ self.regRead(sr2));
                                print("c.xor {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                self.advancePc(.Compressed);
                                return;
                            },
                            0x2 => {
                                self.regWrite(drORsr1, self.regRead(drORsr1) | self.regRead(sr2));
                                print("c.or {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                self.advancePc(.Compressed);
                                return;
                            },
                            0x3 => {
                                self.regWrite(drORsr1, self.regRead(drORsr1) & self.regRead(sr2));
                                print("c.and {s}, {s}, {s}\n", .{ drORsr1.id(), drORsr1.id(), sr2.id() });
                                self.advancePc(.Compressed);
                                return;
                            },
                        }
                    },
                    else => {
                        print("unhandled CA instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            ci.Compressed.CB => |i| {
                const funct3 = i.getFunct3();
                const drORsr1 = i.getDRorSR1();
                switch (funct3) {
                    0x4 => {
                        const funct2 = i.getFunct2();
                        switch (funct2) {
                            0x0, 0x1 => {
                                const shamt = i.getShamt();
                                self.regWrite(drORsr1, self.regRead(drORsr1) >> @intCast(shamt));
                                self.advancePc(.Compressed);
                                print("c.{s} {s}, {s}, {d}\n", .{ if (funct2 == 0) "srli" else "srai", drORsr1.id(), drORsr1.id(), shamt });
                                return;
                            },
                            0x2 => {
                                const imm = i.getImm();
                                self.regWrite(drORsr1, self.regRead(drORsr1) & imm);
                                self.advancePc(.Compressed);
                                print("c.andi {s}, {s}, {d}\n", .{ drORsr1.id(), drORsr1.id(), imm });
                                return;
                            },
                            else => {
                                print("unhandled CB instr: funct3:{} - funct2:{}", .{ funct3, funct2 });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    0x6 => {
                        if (self.regRead(drORsr1) == 0) {
                            const cbImm8 = i.getCBImm8();
                            self.pc = self.pc +% cbImm8;
                            print("c.beqz {s}, {s}, {d}\n", .{ drORsr1.id(), cst.ZR.id(), cbImm8 });
                            return;
                        }
                        self.advancePc(.Compressed);
                    },
                    0x7 => {
                        if (self.regRead(drORsr1) != 0) {
                            const cbImm8 = i.getCBImm8();
                            self.pc = self.pc +% cbImm8;
                            print("c.bnez {s}, {s}, {d}\n", .{ drORsr1.id(), cst.ZR.id(), cbImm8 });
                            return;
                        }
                        self.advancePc(.Compressed);
                    },
                    else => {
                        print("unhandled CB instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            ci.Compressed.CI => |i| {
                const quad = i.getQuad();
                const dr_rs1 = i.getDRorSR1();
                const imm6 = i.getImm6();
                const funct3 = i.getFunct3();
                switch (funct3) {
                    0x0 => {
                        // switch (quad) {}
                        if (!dr_rs1.isZero() and imm6 != 0) {
                            self.regWrite(dr_rs1, self.regRead(dr_rs1) + imm6);
                            self.advancePc(.Compressed);
                            print("c.addi {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                        }
                        if (imm6 == @backingInt(cst.ZR)) {
                            self.advancePc(.Compressed);
                            print("c.nop {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                        }
                        // HINTS:
                    },
                    0x2 => {
                        switch (quad) {
                            .Q1 => {
                                if (!dr_rs1.isZero()) {
                                    self.regWrite(dr_rs1, imm6);
                                    self.advancePc(.Compressed);
                                    print("c.li {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                                }
                            },
                            .Q2 => {
                                if (!dr_rs1.isZero()) {
                                    const offset = i.getLWSPOffset();
                                    const data = self.memRead(self.regRead(cst.SP) +% offset);
                                    self.regWrite(dr_rs1, data);
                                    self.advancePc(.Compressed);
                                    print("c.lwsp {s}, {d}({s})\n", .{ dr_rs1.id(), offset, cst.SP.id() });
                                }
                            },
                            else => return,
                        }
                        // HINTS:
                    },
                    0x3 => {
                        if (imm6 != 0) {
                            self.regWrite(dr_rs1, self.regRead(cst.SP) + imm6 << 4);
                            self.advancePc(.Compressed);
                            print("c.addiw {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                            return;
                        }

                        if (dr_rs1 == cst.SP) {
                            const addimm6 = i.getADDIimm();
                            if (addimm6 != 0) {
                                self.regWrite(cst.SP, self.regRead(cst.SP) + addimm6);
                                self.advancePc(.Compressed);
                                print("c.addi16sp {s}, {s}, {d}\n", .{ dr_rs1.id(), cst.SP.id(), addimm6 });
                            }
                            return;
                        }

                        if ((dr_rs1 != cst.ZR or dr_rs1 != cst.SP) and imm6 != 0) {
                            const imm6_32: u32 = imm6 << 12;
                            var newDR = self.regRead(dr_rs1);
                            newDR &= 0xFFFFF000;
                            newDR ^= imm6_32;
                            self.regWrite(dr_rs1, newDR);
                            print("c.lui {s}, {d}\n", .{ dr_rs1.id(), imm6 });
                            return;
                        }
                    },
                    else => {
                        print("unhandled CI instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            ci.Compressed.CL => |i| {
                const funct3 = i.getFunct3();
                const imm = i.getImm();
                const sr1 = i.getSR1();
                const dr = i.getDR();
                switch (funct3) {
                    0x2 => {
                        const offset = self.regRead(sr1) +% imm;
                        self.regWrite(dr, self.memRead(offset));
                        print("c.lw {s}, {d}({s})\n", .{ dr.id(), imm, sr1.id() });
                        self.advancePc(.Compressed);
                        return;
                    },
                    else => {
                        print("unhandled CL instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            ci.Compressed.CS => |i| {
                const funct3 = i.get_funct3();
                const rs1 = i.get_rs1();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();
                switch (funct3) {
                    0x2 => {
                        const eAddr = offset +% self.regRead(rs1);
                        self.memWrite(eAddr, self.regRead(rs2));
                        print("c.sw {s}, {}({s})\n", .{
                            rs2.id(), offset, rs1.id(),
                        });
                        self.advancePc(.Compressed);
                        return;
                    },
                    else => {
                        std.debug.print("unhandled CS instr: funct3:{}", .{funct3});
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
            ci.Compressed.CSS => |i| {
                const funct3 = i.get_funct3();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();

                if (funct3 == 0x6) {
                    const eAddr = offset +% self.regRead(cst.SP);
                    self.memWrite(eAddr, self.regRead(rs2));
                    print("c.swsp {s}, {}({s})\n", .{
                        rs2.id(), offset, cst.SP.id(),
                    });

                    self.advancePc(.Compressed);
                    return;
                }
            },
            ci.Compressed.CIW => |i| {
                const quad = i.getQuad();
                const funct3 = i.getFunct3();
                const imm = i.getImm();
                const dr = i.getDR();
                switch (quad) {
                    .Q0 => {
                        switch (funct3) {
                            0x0 => {
                                if (imm != 0) {
                                    self.regWrite(dr, imm + self.regRead(cst.SP));
                                    print("c.addi4spn {s}, {d}\n", .{ dr.id(), imm });
                                }
                                self.advancePc(.Compressed);
                                return;
                            },
                            else => {
                                std.debug.print("unhandled CIW instr: funct3:{} Quad:{d}", .{ funct3, quad });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    .Q1 => {
                        switch (funct3) {
                            0x0 => {
                                if (imm != 0) {
                                    self.regWrite(dr, self.regRead(dr) + imm);
                                    print("c.addi {s}, {d}\n", .{ dr.id(), imm });
                                }
                                self.advancePc(.Compressed);
                                return;
                            },
                            else => {
                                std.debug.print("unhandled CIW instr: funct3:{} Quad:{d}", .{ funct3, quad });
                                return EmuError.UnhandledInstruction;
                            },
                        }
                    },
                    else => {
                        std.debug.print("unhandled CIW instr: funct3:{} Quad:{d}", .{ funct3, quad });
                        return EmuError.UnhandledInstruction;
                    },
                }
            },
        }
    }

    fn memRead(self: Self, addr: cst.AddressU32) u32 {
        // print("0x{x:0>4}\n", .{addr});
        var val: u32 = self.memory[addr +% 3];
        val <<= 8;
        val |= self.memory[addr +% 2];
        val <<= 8;
        val |= self.memory[addr +% 1];
        val <<= 8;
        val |= self.memory[addr];

        return val;
    }

    fn memReadU16(self: Self, addr: cst.AddressU16) u16 {
        // print("0x{x:0>4}\n", .{addr});
        var val: u16 = self.memory[addr +% 1];
        val <<= 8;
        val |= self.memory[addr];
        return val;
    }

    // fn mem_read_byte(self: Self, addr: Address) u32 {
    //     print("0x{x:0>4}\n", .{addr});
    //     var val: u32 = self.memory[addr +% 3];
    //     val <<= 8;
    //     val |= self.memory[addr +% 2];
    //     val <<= 8;
    //     val |= self.memory[addr +% 1];
    //     val <<= 8;
    //     val |= self.memory[addr];

    //     return val;
    // }

    fn memWrite(self: *Self, addr: u32, data: u32) void {
        self.memory[addr] = @intCast(data & 0xFF);
        self.memory[addr +% 1] = @intCast((data >> 8) & 0xFF);
        self.memory[addr +% 2] = @intCast((data >> 16) & 0xFF);
        self.memory[addr +% 3] = @intCast((data >> 24) & 0xFF);
    }
};
