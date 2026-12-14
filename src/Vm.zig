const std = @import("std");
const Allocator = std.mem.Allocator;

ip: usize,
stack: Stack,
cur_chunk_slice: ChunkSlice,
chunks: Chunks.Slice,
constants: Constants.Slice,
code: Code.Slice,

const Vm = @This();

pub const BitSize = u8;
pub const IndexSize = usize;
const MAX_LENGTH = 256;
pub const STACK_SIZE = 512;

pub const Float = f64;
pub const Int = i64;
pub const String = []const u8;

pub const Value = union(Tag){

    float: Float,
    int: Int,
    string: String, 

    const Tag = enum(u8) {
        float,
        int,
        string,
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

    pub fn increase(range: *Range) Error!void {
        if (@backingInt(range.cntr) > MAX_LENGTH) return Error.Range;

        const new_end: u8 = @intFromEnum(range.cntr) + 1;
        range.cntr = @enumFromInt(new_end);

    }

    pub fn realIndex(range: Range, index: ByteIndex) RealIndex {
        const index_int: BitSize = @intFromEnum(index);
        const index_int_cast: IndexSize = @intCast(index_int);
        const ri: IndexSize = @intFromEnum(range.start) + index_int_cast;
        return @enumFromInt(ri);
    }

    pub fn currentByteIndex(range: Range) ByteIndex {
        return @fromBackingInt(@backingInt(range.cntr) - 1);
    }
    
};

pub const Stack = struct {
    arr: [STACK_SIZE] Value,
    top: usize,

    const Error = error {
        Empty,
        Full,
    };

    fn pop(stack: *Stack) Error!Value {
        if (stack.top == 0) return Error.Empty;

        stack.top -= 1;
        const value = stack.arr[stack.top];
        return value;
    }

    fn push(stack: *Stack, value: Value) Error!void {
        if (stack.top == stack.arr.len) return Error.Full;
        stack.arr[stack.top] = value;
        stack.top += 1;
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
    ADD,        // param1 param2
    SUBTRACT,
    MULTIPLY,
    DIVIDE,
};

const Result = enum(u2) {
    ok,
    compile_error,
    runtime_error,
};

pub fn deinit(vm: *Vm, gpa: Allocator) void {
    gpa.free(vm.constants);
    gpa.free(vm.code);
    gpa.free(vm.chunks);
}

fn setChunkSlice(vm: *Vm, chunk: *Chunk) void {
    const code_start = @backingInt(chunk.code_range.start);
    const code_cntr = @backingInt(chunk.code_range.cntr);
    const code = vm.code[code_start..code_start + code_cntr];

    const constant_start = @backingInt(chunk.constants_range.start); 
    const constant_cntr = @backingInt(chunk.constants_range.cntr);
    const constants = vm.constants[constant_start..constant_start + constant_cntr];

    vm.cur_chunk_slice = ChunkSlice{.code = code, .constants = constants};
}

pub fn run(vm: *Vm) !void {

    for (vm.chunks) |chunk| {
        var ch = chunk;
        vm.ip = 0;
        vm.setChunkSlice(&ch);
        _ = try vm.execute();
    }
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

//fn printValue(vm: Vm, value: Value) !void {}
//
//fn traceExecution(vm: *Vm) !void {}

fn execute(vm: *Vm) !Result {

    while (true) {
        const instruction = vm.readInstruction();

        switch (instruction) {
            .RETURN => return Result.ok,
            .CONSTANT => {
                //const constant = vm.readConstant();
            },
            .ADD => {},
            .ASSIGN => {},
            .DIVIDE => {},
            .FALSE => {},
            .TRUE => {},
            .IDENT => {},
            .MULTIPLY => {},
            .NEGATE => {},
            .NILL => {},
            .NOT => {},
            .NUMBER_VAL => {},
            .SUBTRACT => {},
        }
    }
}
