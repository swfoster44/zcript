const std = @import("std");

const Vm = @import("../Vm.zig");

depth: Depth,

const Scope = @This();

pub const Depth = u4;
pub const Globals = std.StringHashMap(Vm.Value); //equivalent to asm registers
pub const Locals = std.MultiArrayList(Local);

pub const Local = struct {
    value: Vm.Value,
    depth: Depth,
};
