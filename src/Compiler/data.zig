const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

const BitSize = u8;
const IndexSize = usize;
const MAX_LENGTH = 256;

const Error = error{
    Range,
} || Allocator.Error;

pub const OpCode = enum(BitSize) {
    OP_RETURN,
    OP_CONSTANT,
};

const ByteIndex = enum(BitSize) {
    _,
};

const RealIndex = enum(IndexSize) {
        _,
};

const Value = union(Tag){

    float: f64,

    const Tag = enum {
        float,
    };
};

pub const Chunk = struct {
    code_range: Range,
    constants_range: Range,
};


pub fn DataBlocks(
    comptime code_size: usize, 
    comptime constant_size: usize,
) type {
    
    return struct {
        code: CodeBlock,
        constants: ConstantBlock,

        const Data = @This();
        const CodeBlock = MemBlock(BitSize, code_size);
        const ConstantBlock = MemBlock(Value, constant_size);

        pub fn init(gpa: Allocator) !Data {
           
            return .{
                .code = try CodeBlock.init(gpa),
                .constants = try ConstantBlock.init(gpa),
            }; 
        }

        pub fn deinit(data: *Data, gpa: Allocator) void {
            data.code.deinit(gpa);
            data.constants.deinit(gpa);
        }

        pub fn chunk(data: *Data) Chunk {
            return .{
                .code_range = data.code.range(),
                .constants_range = data.constants.range(),
            };
        }

        pub fn appendOpCode(data: *Data, opc: OpCode) !void {
            const int: u8 = @backingInt(opc);
            _ = data.appendCode(int);
        }

        pub fn appendCode(data: *Data, code: BitSize) !void {
            _ = try data.code.append(code);
        }

        pub fn appendConstantFloat(data: *Data, float: f64) !void {
            const val = Value{.float = float};
            const constant_index = try data.constants.append(val);
            _ = try data.appendCode(@fromBackingInt(constant_index));
        }
    };
}


const Range = struct {
    
    real_start: RealIndex,
    start: ByteIndex,
    end: ByteIndex,


    pub fn len(range: Range) BitSize {
        return @backingInt(range.end) - @backingInt(range.start);
    }

    pub fn increase(range: *Range) Error!void {
        if (range.len() > MAX_LENGTH) return Error.Range;

        const new_end: u8 = @intFromEnum(range.end) + 1;
        range.end = @enumFromInt(new_end);

    }

    pub fn realIndex(range: Range, index: ByteIndex) RealIndex {
        const index_int: BitSize = @intFromEnum(index);
        const index_int_cast: IndexSize = @intCast(index_int);
        const ri: IndexSize = @intFromEnum(range.real_start) + index_int_cast;
        return @enumFromInt(ri);
    }

    pub fn currentByteIndex(range: Range) ByteIndex {
        return @fromBackingInt(range.len() - 1);
    }
    
};


fn MemBlock(comptime T: anytype, comptime N: usize) type {
    return struct {
        mem: Memory,
        cur_range: Range,

        const Memory = std.ArrayList(T);
        const Block = @This();
        
        pub fn init(gpa: Allocator) !Block {
            const r = Range{
                .start = @enumFromInt(0),
                .end = @enumFromInt(0),
                .real_start = @enumFromInt(0),
            };

            return .{
                .mem = try Memory.initCapacity(gpa, N),
                .cur_range = r,
            };
        }

        pub fn deinit(block: *Block, gpa: Allocator) void {
            block.mem.deinit(gpa);
        }

        pub fn range(block: *Block) Range {
            const old_range = block.cur_range;

            block.cur_range = Range{
                .start = @enumFromInt(0),
                .end = @enumFromInt(0),
                .real_start = @enumFromInt(block.mem.items.len),
            };

            return old_range;
        }

        pub fn append(block: *Block, item: T) Error!ByteIndex {
            block.mem.appendAssumeCapacity(item);
            try block.cur_range.increase();
            return block.cur_range.currentByteIndex();
        }
    };
}



test "MemBlock" {
    const gpa = testing.allocator;

    const Block = MemBlock(BitSize, 1024);

    var block = try Block.init(gpa);
    defer block.deinit(gpa);


    // simple append
    const byte_index1 = try block.append(1);
    try testing.expectEqual(0, @backingInt(byte_index1));
    try testing.expectEqual(1, block.mem.items.len);

    // the first range created. RealIndex should match ByteIndex
    const range1 = block.range();
    const real_index1 = range1.realIndex(@fromBackingInt(0));
    try testing.expectEqual(0, @backingInt(real_index1));

         
    // After calling block.range(), a new range should be set in MemBlock.
    // The ByteIndex should restart at zero.
    const byte_index2 = try block.append(1);
    try testing.expectEqual(0, @backingInt(byte_index2));
    try testing.expectEqual(2, block.mem.items.len);

    // This means ByteIndex should be different than RealIndex;
    // a 0 ByteIndex  equals 1 RealIndex
    const range2 = block.range();
    const real_index2 = range2.realIndex(@fromBackingInt(0));
    try testing.expectEqual(1, @backingInt(real_index2));
}
