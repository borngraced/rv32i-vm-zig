const std = @import("std");
const instrMod = @import("instr/mod.zig");
const ci = @import("instr/compressed.zig");
const si = @import("instr/standard.zig");
const register = @import("register.zig");

pub const MEMORY_SIZE = 1 << 32;
pub const MEMORY_TYPE = [MEMORY_SIZE]u8;
const print = std.debug.print;
const Io = std.Io;
const State = union(enum) { Running, Halt, Trap: []u8 };
const PcAddrFormat = instrMod.PcAddrFormat;
const Instruction = instrMod.Instruction;
const AddressU32 = u32;
const AddressU16 = u32;
pub const EmuError = error{UnhandledInstruction};
pub const DebugInfo = packed struct {
    instr: bool,
    mem: bool,
    regs: bool,
};

pub const Emulator = struct {
    pc: u32,
    state: State,
    register: [32]u32,
    memory: []u8,
    csrs: [4096]u32,
    dinfo: DebugInfo,

    const Self = @This();

    pub fn init(alloc: std.mem.Allocator, io: Io, path: []const u8, dinfo: DebugInfo) !Self {
        print("path: {s}\n", .{path});
        const file = try std.Io.Dir.cwd().openFile(io, path, .{ .mode = .read_only });
        defer file.close(io);

        const file_len = try file.length(io);
        var file_reader = file.reader(io, &.{});
        const reader = &file_reader.interface;
        const mem = try reader.readAllocShort(alloc, file_len);

        const p_memory = try alloc.alloc(u8, MEMORY_SIZE);
        @memcpy(p_memory[0..file_len], mem);

        print("Program Loaded. PC=(0x0). Length=(0x{x:0>4})\n", .{file_len});
        return .{ .pc = 0, .state = .Running, .memory = p_memory, .csrs = undefined, .register = undefined, .dinfo = dinfo };
    }

    pub fn advancePc(self: *Self, by: PcAddrFormat) void {
        const size: u8 = switch (by) {
            PcAddrFormat.Standard => 4,
            PcAddrFormat.Compressed => 2,
        };

        self.pc +%= size;
    }

    pub fn fetch(self: Self) !Instruction {
        const instr = self.memReadU16(self.pc);
        const STANDARD_QUANDRANT = 0b11;
        if (instr & 0b11 != STANDARD_QUANDRANT) {
            return try Instruction.init(self, u16, instr, self.pc);
        }
        const instr32 = self.memRead(self.pc);
        return try Instruction.init(self, u32, instr32, self.pc);
    }

    pub fn regRead(self: Self, reg: register.R) u32 {
        if (reg.isZero()) return 0;
        return self.register[@backingInt(reg)];
    }

    pub fn regWrite(self: *Self, reg: register.R, value: u32) void {
        if (reg.isZero()) return;
        self.register[@backingInt(reg)] = value;
    }

    pub fn memRead(self: Self, addr: AddressU32) u32 {
        var val: u32 = self.memory[addr +% 3];
        val <<= 8;
        val |= self.memory[addr +% 2];
        val <<= 8;
        val |= self.memory[addr +% 1];
        val <<= 8;
        val |= self.memory[addr];

        return val;
    }

    pub fn memReadU16(self: Self, addr: AddressU16) u16 {
        var val: u16 = self.memory[addr +% 1];
        val <<= 8;
        val |= self.memory[addr];
        return val;
    }

    pub fn memWrite(self: *Self, addr: u32, data: u32) void {
        self.memory[addr] = @intCast(data & 0xFF);
        self.memory[addr +% 1] = @intCast((data >> 8) & 0xFF);
        self.memory[addr +% 2] = @intCast((data >> 16) & 0xFF);
        self.memory[addr +% 3] = @intCast((data >> 24) & 0xFF);
    }

    pub fn csrRead(self: *Self, addr: u32) u32 {
        return self.csrs[addr];
    }

    pub fn csrWrite(self: *Self, addr: u32, value: u32) void {
        self.csrs[addr] = value;
    }

    pub fn traceInstr(self: Self, comptime fmt: []const u8, args: anytype) void {
        if (self.dinfo.instr) std.debug.print(fmt, args);
    }
    pub fn traceMem(self: Self, comptime fmt: []const u8, args: anytype) void {
        if (self.dinfo.mem) std.debug.print(fmt, args);
    }
    pub fn traceReg(self: Self, comptime fmt: []const u8, args: anytype) void {
        if (self.dinfo.regs) std.debug.print(fmt, args);
    }
};
