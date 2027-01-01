const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Compiler = @import("Compiler.zig");
const Ast = @import("Parser/Ast.zig");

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
    ident: String,
    nill: Char,

    const Tag = enum(u8) {
        float,
        int,
        string,
        char,
        boolean,
        ident,
        nill,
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
    MOV,
    LOAD,
    TRUE,
    FALSE,
    NOT,
    NEGATE,
    ADD, // param1 param2
    SUBTRACT,
    MULTIPLY,
    DIVIDE,
    EQUAL,
    GREATER,
    LESS,
    JIF, // jump if false
};

const Result = enum(u2) {
    Ok,
    ParserError,
    CompileError,
    RuntimeError,
};

const Error = enum {
    NotANumber,
    NotABinaryOperator,
    NotABoolean,
    NotFalsifiable,
    StackEmpty,
    NotIdentifier,
    IdentifierNotSet,
    InvalidOperand,
    InvalidBoolOpCode,
    InvalidNullOperator,
};

fn runtimeError(vm: *Vm, err: Error) !Result {
    const msg = switch (err) {
        .NotANumber => "Operand must be a number.",
        .NotABinaryOperator => "Invalid binary operation.",
        .NotABoolean => "Value is not a boolean",
        .NotFalsifiable => "Value is not falsifiable",
        .NotIdentifier => "value is not a identifier",
        .StackEmpty => "stack is empty",
        .IdentifierNotSet => "undeclared identifier",
        .InvalidOperand => "invalid binary operation ",
        .InvalidBoolOpCode => "invalid operation for boolean type",
        .InvalidNullOperator => "cannot perform operation on nill",
    };

    try vm.writer.print("{s}\n", .{msg});
    try vm.writer.flush();
    return Result.RuntimeError;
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

pub fn run(
    gpa: Allocator,
    arena: Allocator,
    source: []const u8,
    stderr: *Io.Writer,
    stdout: *Io.Writer,
    trace: bool,
    debug: bool,
) !Result {
    var ast = try Ast.parse(gpa, source);
    defer ast.deinit(gpa);
    errdefer ast.deinit(gpa);

    if (ast.errors.len > 0) {
        try ast.renderParserErrors(gpa, stderr);
        return Result.ParserError;
    }

    if (debug) {
        const string = try ast.render(gpa, false);
        defer gpa.free(string);
        errdefer gpa.free(string);

        try stdout.print("{s}\n\n", .{string});
        try stdout.flush();
    }

    var compiler = Compiler{
        .gpa = gpa,
        .ast = &ast,
        .ierror = null,
        .code = .empty,
        .constants = .empty,
        .chunks = .empty,
        //safety: this will be set by compiler.newChunk()
        .chunk = undefined,
    };
    defer compiler.chunks.deinit(gpa);
    defer compiler.constants.deinit(gpa);
    defer compiler.code.deinit(gpa);

    errdefer compiler.chunks.deinit(gpa);
    errdefer compiler.constants.deinit(gpa);
    errdefer compiler.code.deinit(gpa);

    compiler.newChunk();
    try compiler.evalNodes(@fromBackingInt(0));

    if (compiler.ierror) |_| {
        try compiler.renderCompilerErrors(stderr);
        return Result.CompileError;
    }

    if (debug) try compiler.disassemble(arena, stdout);

    var globals = Vm.Globals.init(gpa);
    defer globals.deinit();
    errdefer globals.deinit();

    try globals.ensureTotalCapacity(MAX_GLOBALS);

    var vm = Vm{
        .constants = try compiler.constants.toOwnedSlice(gpa),
        .code = try compiler.code.toOwnedSlice(gpa),
        .chunks = try compiler.chunks.toOwnedSlice(gpa),
        .ip = 0,
        //Safety: set by call to setChunkSlice().
        .cur_chunk_slice = undefined,
        .stack = try Vm.Stack.initCapacity(gpa, Vm.STACK_SIZE),
        .writer = stdout,
        .gpa = gpa,
        .trace_execution = trace,
        .globals = globals,
    };

    defer gpa.free(vm.constants);
    defer gpa.free(vm.code);
    defer gpa.free(vm.chunks);
    defer vm.stack.deinit(gpa);

    errdefer gpa.free(vm.constants);
    errdefer gpa.free(vm.code);
    errdefer gpa.free(vm.chunks);
    errdefer vm.stack.deinit(gpa);

    for (vm.chunks) |chunk| {
        var ch = chunk;
        vm.ip = 0;
        vm.setChunkSlice(&ch);
        const result = try vm.execute();

        if (result == Result.CompileError or result == Result.RuntimeError) {
            return result;
        }
    }

    return Result.Ok;
}

fn printValue(vm: Vm, value: *Value) !void {
    switch (value.*) {
        .boolean => try vm.writer.print("{any}", .{value.boolean}),
        .char => try vm.writer.print("{c}", .{value.char}),
        .float => try vm.writer.print("{d:.5}", .{value.float}),
        .int => try vm.writer.print("{d}", .{value.int}),
        .string => try vm.writer.print("{s}", .{value.string}),
        .ident => try vm.writer.print("{s}", .{value.ident}),
        .nill => try vm.writer.print("{s}", .{"nill"}),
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
            .RETURN => return Result.Ok,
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
                if (result != .Ok) return result;
            },

            .FALSE => vm.stack.appendAssumeCapacity(Value{ .boolean = false }),
            .TRUE => vm.stack.appendAssumeCapacity(Value{ .boolean = true }),

            // move value from the stack and put it in globals.
            .MOV => {
                if (vm.stack.pop()) |ident| {
                    if (vm.stack.pop()) |value| {
                        const ident_string = ident.ident;
                        vm.globals.putAssumeCapacity(ident_string, value);
                    } else {
                        return vm.runtimeError(Error.StackEmpty);
                    }
                } else {
                    return vm.runtimeError(Error.StackEmpty);
                }
            },

            // load value from globals into the stack.
            .LOAD => {
                if (vm.stack.pop()) |value| {
                    switch (value) {
                        .ident => {
                            if (vm.globals.get(value.ident)) |ident_value| {
                                vm.stack.appendAssumeCapacity(ident_value);
                            } else {
                                return vm.runtimeError(.IdentifierNotSet);
                            }
                        },
                        else => return vm.runtimeError(.NotIdentifier),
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
                        .ident => {},
                        else => return try vm.runtimeError(.NotANumber),
                    }
                } else {
                    return vm.runtimeError(Error.StackEmpty);
                }
            },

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

            .JIF => {
                if (vm.stack.pop()) |condition| {
                    if (!condition.boolean) {
                        vm.ip += 1;
                    }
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

//fn isBool(_: Vm, value: *Value) bool {
//    return switch (value.*) {
//        .boolean => true,
//        else => false,
//    };
//}

// for now, only bools and nill can be falsey
//fn isFalsey(vm: Vm, value: *Value) bool {
//    return vm.isNill(value) or vm.isBool(value);
//}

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
    var rh_value = if (vm.stack.pop()) |value| value else return try vm.runtimeError(.StackEmpty);
    var lh_value = if (vm.stack.pop()) |value| value else return try vm.runtimeError(.StackEmpty);

    switch (rh_value) {
        .char,
        .ident,
        .string,
        => return try vm.runtimeError(.InvalidOperand),

        .float,
        .int,
        => {
            switch (lh_value) {
                .float,
                .int,
                => {
                    const rh_float = vm.toFloat(&rh_value);
                    const lh_float = vm.toFloat(&lh_value);

                    switch (operator) {
                        .ADD => vm.stack.appendAssumeCapacity(Value{ .float = lh_float + rh_float }),
                        .SUBTRACT => vm.stack.appendAssumeCapacity(Value{ .float = lh_float - rh_float }),
                        .MULTIPLY => vm.stack.appendAssumeCapacity(Value{ .float = lh_float * rh_float }),
                        .DIVIDE => vm.stack.appendAssumeCapacity(Value{ .float = lh_float / rh_float }),
                        .EQUAL => vm.stack.appendAssumeCapacity(Value{ .boolean = lh_float == rh_float }),
                        .LESS => vm.stack.appendAssumeCapacity(Value{ .boolean = lh_float < rh_float }),
                        .GREATER => vm.stack.appendAssumeCapacity(Value{ .boolean = lh_float > rh_float }),
                        else => return try vm.runtimeError(.NotABinaryOperator),
                    }
                },

                else => return vm.runtimeError(.InvalidOperand),
            }
        },

        .boolean => {
            switch (lh_value) {
                .boolean => {
                    switch (operator) {
                        .EQUAL => vm.stack.appendAssumeCapacity(
                            Value{ .boolean = lh_value.boolean == rh_value.boolean },
                        ),

                        else => return vm.runtimeError(.InvalidBoolOpCode),
                    }
                },

                else => return vm.runtimeError(.InvalidOperand),
            }
        },

        .nill => {
            switch (lh_value) {
                .nill => {
                    switch (operator) {
                        .EQUAL => vm.stack.appendAssumeCapacity(
                            .{ .boolean = lh_value.nill == rh_value.nill },
                        ),

                        else => return vm.runtimeError(.InvalidNullOperator),
                    }
                },

                else => return vm.runtimeError(.InvalidNullOperator),
            }
        },
    }

    return Result.Ok;
}

test {
    _ = @import("Parser/Ast.zig");
    _ = @import("Compiler.zig");
}
