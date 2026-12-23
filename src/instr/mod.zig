const Standard = @import("standard.zig").Standard;
const Compressed = @import("compressed.zig").Compressed;
const Emulator = @import("../emulator.zig").Emulator;

pub const PcAddrFormat = enum { Standard, Compressed };

const InstructionError = error{InvalidInstruction};

pub const Instruction = union(enum) {
    Standard: Standard,
    Compressed: Compressed,

    const Self = @This();
    pub fn init(emu: Emulator, comptime T: type, instr: T, pc: u32) !Self {
        emu.traceInstr("{x:0>4}: ", .{pc});
        return switch (T) {
            u16 => {
                emu.traceInstr("00{x:0>2}            ", .{instr});
                return .{ .Compressed = try Compressed.init(emu, instr) };
            },
            u32 => {
                emu.traceInstr("{x:0>8}        ", .{instr});
                return .{ .Standard = try Standard.init(emu, instr) };
            },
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
