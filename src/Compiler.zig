const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const data = @import("Compiler/data.zig");
const Compiler = @This();

gpa: Allocator,
compile_data: Data,

const Data = data.DataBlocks(1024, 1024);




test {
    _ = @import("Compiler/data.zig");
}
