const std = @import("std");
const Compiler = @import("Compiler.zig");

ip: usize,

const Vm = @This();

pub const BitSize = u8;
const IndexSize = usize;
const MAX_LENGTH = 256;

pub const Float = f64;
pub const Int = i64;
pub const String = []const u8;

pub const Value = union(Tag){

    float: Float,
    int: Int,
    string: String, 

    const Tag = enum {
        float,
        int,
        string,
    };
};

pub const Code = std.ArrayList(BitSize);
pub const Constants = std.MultiArrayList(Value);
pub const Chunks = std.MultiArrayList(Chunk);

pub const Chunk = struct {
    code_range: Range,
    constants_range: Range,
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


pub const OpCode = enum(BitSize) {
    RETURN,
    CONSTANT, //arg
    IDENT,
    ASSIGN,
    INTEGER,
};

const Result = enum(u2) {
    ok,
    compile_error,
    runtime_error,
};



