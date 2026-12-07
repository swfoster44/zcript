const bytecode = @import("Compiler/bytecode.zig");
const Compiler = @import("Compiler.zig");

const Vm = @This();

chunk: *bytecode.Chunk,
ip: usize,
data: Compiler.Data,

const Result = enum(u2) {
    ok,
    compile_error,
    runtime_error,
};

pub fn interpret(vm: *Vm, chunk: *bytecode.Chunk) Result {
    vm.chunk = chunk;
    vm.ip = chunk.code_range.real_start;
}
