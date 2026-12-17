const std = @import("std");
const Standard = @import("standard.zig").Standard;
const Compressed = @import("compressed.zig").Compressed;
const Emulator = @import("../emulator.zig").Emulator;

pub const PcAddrFormat = enum { Standard, Compressed };

const InstructionError = error{InvalidInstruction};

pub const Instruction = union(enum) {
    Standard: Standard,
    Compressed: Compressed,

    const Self = @This();
    pub fn init(comptime T: type, instr: T) !Self {
        return switch (T) {
            u16 => .{ .Compressed = try Compressed.init(instr) },
            u32 => .{ .Standard = try Standard.init(instr) },
            else => return InstructionError.InvalidInstruction,
        };
    }

    pub fn execute(self: Self, emu: *Emulator) !void {
        try switch (self) {
            .Compressed => |i| i.execute(emu),
            .Standard => |i| i.execute(emu),
        };
    }
};
