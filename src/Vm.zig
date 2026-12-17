const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

ip: usize,
stack: Stack,
cur_chunk_slice: ChunkSlice,
chunks: Chunks.Slice,
constants: Constants.Slice,
code: Code.Slice,
writer: *Io.Writer,
gpa: Allocator,

const Vm = @This();

pub const BitSize = u8;
pub const IndexSize = usize;
const MAX_LENGTH = 256;
pub const STACK_SIZE = 512;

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

pub const Stack = struct {
    arr: [STACK_SIZE]Value,
    top: usize,

    const Error = error{
        Empty,
        Full,
    };

    fn pop(stack: *Stack) Stack.Error!Value {
        if (stack.top == 0) return Stack.Error.Empty;

        stack.top -= 1;
        const value = stack.arr[stack.top];
        //Safety: clearing values on the  stack, don't access the array past 'top'
        stack.arr[stack.top] = undefined;
        return value;
    }

    fn push(stack: *Stack, value: Value) Stack.Error!void {
        if (stack.top == stack.arr.len) return Stack.Error.Full;
        stack.arr[stack.top] = value;
        stack.top += 1;
    }

    fn reset(stack: *Stack) void {
        stack.top = 0;
    }
};

pub const OpCode = enum(BitSize) {
    RETURN,
    CONSTANT, // param
    IDENT,
    ASSIGN,
    TRUE,
    FALSE,
    NUMBER_VAL,
    NOT,
    NEGATE,
    NILL,
    ADD, // param1 param2
    SUBTRACT,
    MULTIPLY,
    DIVIDE,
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
};

fn runtimeError(vm: *Vm, err: Error) !Result {
    const msg = switch (err) {
        .NotANumber => "Operand must be a number.",
        .NotABinaryOperator => "Invalid binary operation.",
        .NotABoolean => "Value is not a boolean",
        .NotFalsifiable => "Value is not falsifiable",
    };

    try vm.writer.print("{s}\n", .{msg});
    try vm.writer.flush();
    return Result.runtime_error;
}

pub fn deinit(vm: *Vm) void {
    vm.gpa.free(vm.constants);
    vm.gpa.free(vm.code);
    vm.gpa.free(vm.chunks);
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

fn execute(vm: *Vm) !Result {
    while (true) {
        const instruction = vm.readInstruction();

        switch (instruction) {
            .RETURN => return Result.ok,
            .CONSTANT => try vm.stack.push(vm.readConstant()),

            .ADD,
            .SUBTRACT,
            .MULTIPLY,
            .DIVIDE,
            => |operator| {
                const result = try vm.binaryOperation(operator);
                if (result != .ok) return result;
            },

            .FALSE => try vm.stack.push(Value{ .boolean = false }),
            .TRUE => try vm.stack.push(Value{ .boolean = true }),

            .ASSIGN => {},

            .IDENT => {},

            .NEGATE => {
                const value = try vm.stack.pop();

                switch (value) {
                    .int => try vm.stack.push(Value{ .int = -value.int }),
                    .float => try vm.stack.push(Value{ .float = -value.float }),
                    else => return try vm.runtimeError(.NotANumber),
                }
            },

            .NILL => try vm.stack.push(Value{ .char = 0 }),

            .NOT => {
                var value = try vm.stack.pop();
                switch (value) {
                    .boolean => try vm.stack.push(Value{ .boolean = !value.boolean }),
                    .char => |c| {
                        if (vm.isNill(&value)) {
                            try vm.stack.push(Value{ .char = c });
                        }

                        return try vm.runtimeError(.NotFalsifiable);
                    },
                    else => return try vm.runtimeError(.NotABoolean),
                }
            },

            .NUMBER_VAL => {},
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
    const constant = vm.cur_chunk_slice.constants[vm.ip];
    vm.ip += 1;
    return constant;
}

fn getTag(_: *Vm, value: *Value) Value.Tag {
    return switch (value.*) {
        .int => Value.Tag.int,
        .float => Value.Tag.float,
        .string => Value.Tag.string,
        .char => Value.Tag.string,
        .boolean => Value.Tag.boolean,
    };
}

fn binaryOperation(vm: *Vm, operator: OpCode) !Result {
    var first = try vm.stack.pop();
    var second = try vm.stack.pop();

    const second_tag = vm.getTag(&second);

    switch (vm.getTag(&first)) {
        .int => |t| {
            if (t == second_tag) {
                // int op int

                switch (operator) {
                    .ADD => try vm.stack.push(Value{ .int = first.int + second.int }),
                    .SUBTRACT => try vm.stack.push(Value{ .int = first.int - second.int }),
                    .MULTIPLY => try vm.stack.push(Value{ .int = first.int * second.int }),
                    .DIVIDE => try vm.stack.push(Value{ .int = @divFloor(first.int, second.int) }),
                    else => return try vm.runtimeError(.NotABinaryOperator),
                }
            } else if (second == .float) {
                // int op float

                const result: Float = @floatFromInt(first.int);

                switch (operator) {
                    .ADD => try vm.stack.push(Value{ .float = result + second.float }),
                    .SUBTRACT => try vm.stack.push(Value{ .float = result - second.float }),
                    .MULTIPLY => try vm.stack.push(Value{ .float = result * second.float }),
                    .DIVIDE => try vm.stack.push(Value{ .float = result / second.float }),
                    else => return try vm.runtimeError(.NotABinaryOperator),
                }
            } else {
                return try vm.runtimeError(.NotANumber);
            }
        },

        .float => |t| {
            if (t == second_tag) {
                //float op float

                switch (operator) {
                    .ADD => try vm.stack.push(Value{ .float = first.float + second.float }),
                    .SUBTRACT => try vm.stack.push(Value{ .float = first.float - second.float }),
                    .MULTIPLY => try vm.stack.push(Value{ .float = first.float * second.float }),
                    .DIVIDE => try vm.stack.push(Value{ .float = first.float / second.float }),
                    else => return try vm.runtimeError(.NotABinaryOperator),
                }
            } else if (second_tag == .int) {
                //float op int

                const result: Float = @floatFromInt(second.int);

                switch (operator) {
                    .ADD => try vm.stack.push(Value{ .float = first.float + result }),
                    .SUBTRACT => try vm.stack.push(Value{ .float = first.float - result }),
                    .MULTIPLY => try vm.stack.push(Value{ .float = first.float * result }),
                    .DIVIDE => try vm.stack.push(Value{ .float = first.float / result }),
                    else => return try vm.runtimeError(.NotABinaryOperator),
                }
            } else {
                return try vm.runtimeError(.NotANumber);
            }
        },
        else => return try vm.runtimeError(.NotANumber),
    }

    return Result.ok;
}
