const std = @import("std");
const Io = std.Io;
const print = std.debug.print;

const Compressed = @import("instr/compressed.zig").Compressed;
const Standard = @import("instr/standard.zig").Standard;
const emulator = @import("emulator.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var args = init.minimal.args.iterate();
    _ = args.next();
    const path = args.next() orelse @panic("cannot find program path");

    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const dinfo = dInfoParser(init.environ_map.get("EM_DEBUG") orelse "");
    var emu = try emulator.Emulator.init(alloc, io, path, dinfo);

    while (emu.state == .Running) {
        const instr = try emu.fetch();
        try instr.execute(&emu);
    }
}

fn dInfoParser(value: []const u8) emulator.DebugInfo {
    var slices = std.mem.splitScalar(u8, value, ',');
    var dinfo: emulator.DebugInfo = .{ .instr = false, .mem = false, .regs = false };
    while (slices.next()) |part| {
        if (std.mem.eql(u8, part, "instr")) {
            dinfo.instr = true;
        } else if (std.mem.eql(u8, part, "mem")) {
            dinfo.mem = true;
        } else if (std.mem.eql(u8, part, "regs")) {
            dinfo.regs = true;
        }
    }
    return dinfo;
}
