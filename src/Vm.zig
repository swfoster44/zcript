const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Ierror = @import("Ierror.zig");

ip: usize,
stack: Stack,
cur_chunk_slice: ChunkSlice,
chunks: Chunks.Slice,
constants: Constants.Slice,
code: Code.Slice,
writer: *Io.Writer,
gpa: Allocator,
trace_execution: bool,
globals: Globals,

const Vm = @This();

pub const BitSize = u8;
pub const IndexSize = usize;
const MAX_LENGTH = 256;
pub const STACK_SIZE = 512;
pub const MAX_GLOBALS = 10;

pub const Float = f64;
pub const Int = i64;
pub const String = []const u8;
pub const Char = u8;
pub const Boolean = bool;

pub const Value = union(Tag) {
    float: Float,
    int: Int,
    string: String,
    char: Char,
    boolean: Boolean,

    const Tag = enum(u8) {
        float,
        int,
        string,
        char,
        boolean,
    };
};

pub const Code = std.ArrayList(BitSize);
pub const Constants = std.ArrayList(Value);
pub const Chunks = std.ArrayList(Chunk);

pub const Chunk = struct {
    code_range: Range,
    constants_range: Range,
};

pub const ChunkSlice = struct {
    code: []u8,
    constants: []Vm.Value,
};

pub const Range = struct {
    start: RealIndex,
    cntr: ByteIndex,

    pub const Error = error{
        Range,
    };

    pub const ByteIndex = enum(BitSize) {
        _,
    };

    pub const RealIndex = enum(IndexSize) {
        _,
    };

    pub fn increase(range: *Range) Range.Error!void {
        if (@backingInt(range.cntr) > MAX_LENGTH) return Range.Error.Range;

        const new_end: u8 = @backingInt(range.cntr) + 1;
        range.cntr = @fromBackingInt(@intCast(new_end));
    }

    pub fn realIndex(range: Range, index: ByteIndex) RealIndex {
        const index_int: BitSize = @backingInt(index);
        const index_int_cast: IndexSize = @intCast(index_int);
        const ri: IndexSize = @backingInt(range.start) + index_int_cast;
        return @fromBackingInt(@intCast(ri));
    }

    pub fn currentByteIndex(range: Range) ByteIndex {
        return @fromBackingInt(@backingInt(range.cntr) - 1);
    }
};

pub const Stack = std.ArrayList(Value);
pub const Globals = std.StringHashMap(Value); //equivalent to asm registers

pub const OpCode = enum(BitSize) {
    PRINT,
    RETURN,
    CONSTANT, // param
    IDENT,
    ASSIGN,
    TRUE,
    FALSE,
    NOT,
    NEGATE,
    NILL,
    ADD, // param1 param2
    SUBTRACT,
    MULTIPLY,
    DIVIDE,
    EQUAL,
    GREATER,
    LESS,
};

const Result = enum(u2) {
    ok,
    compile_error,
    runtime_error,
};

const Error = enum {
    NotANumber,
    NotABinaryOperator,
    NotABoolean,
    NotFalsifiable,
    StackEmpty,
    NotIdentifier,
};

fn runtimeError(vm: *Vm, err: Error) !Result {
    const msg = switch (err) {
        .NotANumber => "Operand must be a number.",
        .NotABinaryOperator => "Invalid binary operation.",
        .NotABoolean => "Value is not a boolean",
        .NotFalsifiable => "Value is not falsifiable",
        .NotIdentifier => "value is not a identifier",
        .StackEmpty => "stack is empty",
    };

    try vm.writer.print("{s}\n", .{msg});
    try vm.writer.flush();
    return Result.runtime_error;
}

pub fn deinit(vm: *Vm) void {
    vm.gpa.free(vm.constants);
    vm.gpa.free(vm.code);
    vm.gpa.free(vm.chunks);
    vm.stack.deinit(vm.gpa);
    vm.globals.deinit();
}

fn setChunkSlice(vm: *Vm, chunk: *Chunk) void {
    const code_start = @backingInt(chunk.code_range.start);
    const code_cntr = @backingInt(chunk.code_range.cntr);
    const code = vm.code[code_start .. code_start + code_cntr];

    const constant_start = @backingInt(chunk.constants_range.start);
    const constant_cntr = @backingInt(chunk.constants_range.cntr);
    const constants = vm.constants[constant_start .. constant_start + constant_cntr];

    vm.cur_chunk_slice = ChunkSlice{ .code = code, .constants = constants };
}

pub fn run(vm: *Vm) !Result {
    for (vm.chunks) |chunk| {
        var ch = chunk;
        vm.ip = 0;
        vm.setChunkSlice(&ch);
        const result = try vm.execute();

        if (result == Result.compile_error or result == Result.runtime_error) {
            return result;
        }
    }

    return Result.ok;
}

fn printValue(vm: Vm, value: *Value) !void {
    switch (value.*) {
        .boolean => try vm.writer.print("{any}", .{value.boolean}),
        .char => try vm.writer.print("{c}", .{value.char}),
        .float => try vm.writer.print("{d:.2}", .{value.float}),
        .int => try vm.writer.print("{d}", .{value.int}),
        .string => try vm.writer.print("{s}", .{value.string}),
    }
}

fn execute(vm: *Vm) !Result {
    while (true) {
        const instruction = vm.readInstruction();

        if (vm.trace_execution) {
            try vm.writer.print("== Stack Trace ==\n", .{});
            try vm.writer.flush();

            for (vm.stack.items) |value| {
                try vm.writer.print("[", .{});

                var v = value;
                try vm.printValue(&v);

                try vm.writer.print("]\n", .{});

                try vm.writer.flush();
            }

            try vm.writer.print("\n", .{});
            try vm.writer.flush();
        }

        switch (instruction) {
            .RETURN => return Result.ok,
            .CONSTANT => vm.stack.appendAssumeCapacity(vm.readConstant()),

            .EQUAL,
            .GREATER,
            .LESS,
            .ADD,
            .SUBTRACT,
            .MULTIPLY,
            .DIVIDE,
            => |operator| {
                const result = try vm.binaryOperation(operator);
                if (result != .ok) return result;
            },

            .FALSE => vm.stack.appendAssumeCapacity(Value{ .boolean = false }),
            .TRUE => vm.stack.appendAssumeCapacity(Value{ .boolean = true }),

            .ASSIGN => {
                if (vm.stack.pop()) |ident| {
                    if (vm.stack.pop()) |value| {
                        const ident_string = ident.string;
                        vm.globals.putAssumeCapacity(ident_string, value);
                    } else {
                        return vm.runtimeError(Error.StackEmpty);
                    }
                } else {
                    return vm.runtimeError(Error.StackEmpty);
                }
            },

            .IDENT => vm.stack.appendAssumeCapacity(vm.readConstant()),

            .NEGATE => {
                if (vm.stack.pop()) |value| {
                    switch (value) {
                        .int => vm.stack.appendAssumeCapacity(Value{ .int = -value.int }),
                        .float => vm.stack.appendAssumeCapacity(Value{ .float = -value.float }),
                        else => return try vm.runtimeError(.NotANumber),
                    }
                } else {
                    return vm.runtimeError(Error.StackEmpty);
                }
            },

            .NILL => vm.stack.appendAssumeCapacity(Value{ .char = 0 }),

            .NOT => {
                if (vm.stack.pop()) |value| {
                    switch (value) {
                        .boolean => vm.stack.appendAssumeCapacity(Value{ .boolean = !value.boolean }),
                        .char => |c| {
                            var v = value;
                            if (vm.isNill(&v)) { //TODO: I think this should return a bool
                                vm.stack.appendAssumeCapacity(Value{ .char = c });
                            }
                            return try vm.runtimeError(.NotFalsifiable);
                        },
                        else => return try vm.runtimeError(.NotABoolean),
                    }
                } else {
                    return try vm.runtimeError(Error.StackEmpty);
                }
            },

            .PRINT => {
                if (vm.stack.pop()) |ident_value| {
                    var iv = ident_value;
                    try vm.printValue(&iv);
                } else {
                    return try vm.runtimeError(Error.StackEmpty);
                }
            },
        }
    }
}

fn isNill(_: Vm, value: *Value) bool {
    return switch (value.*) {
        .char => if (value.char == 0) true else false,
        else => false,
    };
}

fn isBool(_: Vm, value: *Value) bool {
    return switch (value.*) {
        .boolean => true,
        else => false,
    };
}

// for now, only bools and nill can be falsey
fn isFalsey(vm: Vm, value: *Value) bool {
    return vm.isNill(value) or vm.isBool(value);
}

fn readInstruction(vm: *Vm) OpCode {
    const opcode: OpCode = @fromBackingInt(vm.cur_chunk_slice.code[vm.ip]);
    vm.ip += 1;
    return opcode;
}

fn readConstant(vm: *Vm) Value {
    const constant_index = vm.cur_chunk_slice.code[vm.ip];
    const constant = vm.cur_chunk_slice.constants[constant_index];
    vm.ip += 1;
    return constant;
}

fn toFloat(_: *Vm, value: *Value) Float {
    return switch (value.*) {
        .int => @floatFromInt(value.int),
        .float => value.float,
        else => unreachable,
    };
}

fn binaryOperation(vm: *Vm, operator: OpCode) !Result {
    var first = if (vm.stack.pop()) |value| value else return try vm.runtimeError(.StackEmpty);
    var second = if (vm.stack.pop()) |value| value else return try vm.runtimeError(.StackEmpty);

    const first_float = vm.toFloat(&first);
    const second_float = vm.toFloat(&second);

    switch (operator) {
        .ADD => vm.stack.appendAssumeCapacity(Value{ .float = first_float + second_float }),
        .SUBTRACT => vm.stack.appendAssumeCapacity(Value{ .float = first_float - second_float }),
        .MULTIPLY => vm.stack.appendAssumeCapacity(Value{ .float = first_float * second_float }),
        .DIVIDE => vm.stack.appendAssumeCapacity(Value{ .float = first_float / second_float }),
        .EQUAL => vm.stack.appendAssumeCapacity(Value{ .boolean = first_float == second_float }),
        .LESS => vm.stack.appendAssumeCapacity(Value{ .boolean = first_float < second_float }),
        .GREATER => vm.stack.appendAssumeCapacity(Value{ .boolean = first_float > second_float }),
        else => return try vm.runtimeError(.NotABinaryOperator),
    }

    return Result.ok;
}
