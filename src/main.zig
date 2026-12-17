const std = @import("std");
const Io = std.Io;
const print = std.debug.print;

const Compressed = @import("instr/compressed.zig").Compressed;
const Standard = @import("instr/standard.zig").Standard;
const Emulator = @import("emulator.zig").Emulator;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var args = init.minimal.args.iterate();
    _ = args.next();
    const path = args.next() orelse @panic("cannot find program bin");

    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    var emu = try Emulator.init(alloc, io, path);

    while (emu.state == .Running) {
        const instr = try emu.fetch();
        try instr.execute(&emu);
        try std.Io.sleep(io, .fromMilliseconds(40), .awake);
    }
}
