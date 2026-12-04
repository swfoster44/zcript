const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Compiler = @This();

gpa: Allocator,

const Offset = usize;
const Value = f64;

pub const OpCode = enum(u8) {
    OP_RETURN,
    OP_CONSTANT,
    _,
};

pub const Chunk = struct {
    code: Code,
    constants: Values,
    lines: Lines,
   
    const MAX_BIT_SIZE = 256;
    const BIT_SIZE = u8;
    const Code = std.ArrayList(BIT_SIZE);
    const Values = std.ArrayList(Value);
    const Lines = std.MultiArrayList(LineRange);
   
    const Error = error {
        OutOfMemory,
    };

    const LineRange = struct {
        start: BIT_SIZE,
        end: BIT_SIZE
    };

    pub fn init(gpa: Allocator) !Chunk {
        const code = try Code.initCapacity(gpa, MAX_BIT_SIZE);
        const constants = try Code.initCapacity(gpa, MAX_BIT_SIZE);

        return .{
            .code = code,
            .constants = constants,
            .lines = .empty,
        };
    }

    pub fn deinit(chunk: *Chunk, gpa: Allocator) void {
        chunk.code.deinit(gpa);
        chunk.constants.deinit(gpa);
    }

    pub fn addOpCode(chunk: *Chunk, opc: OpCode) void {
        chunk.code.appendAssumeCapacity(@intFromEnum(opc));
    }

    pub fn addConstant(chunk: *Chunk, value: Value) Error!void {

        if (chunk.constants.items.len < MAX_BIT_SIZE) {
            const index: u8 = @intCast(chunk.constants.items.len);
            chunk.constants.appendAssumeCapacity(value);
            chunk.code.appendAssumeCapacity(index);
        } 

        return Error.OutOfMemory;
    }
};

pub const Disassembler = struct {
    writer: *Io.Writer,

    fn print(dis: Disassembler, comptime fmt: []const u8, args: anytype) void {
        dis.writer.print(fmt, args) catch {
            std.debug.panic("could not write disassembler", .{});
        };

        dis.writer.flush() catch {
            std.debug.panic("could not flush disassembler", .{});
        };
    }

    pub fn disassembleChunk(dis: *Disassembler, chunk: *Chunk, name: []const u8) void {
        dis.print("== {s} ==\n", .{name});

        var offset: Offset = 0;
        while (offset < chunk.code.items.len) {
            offset = dis.disassembleInstruction(chunk, offset);
        }
    }

    fn disassembleInstruction(dis: *Disassembler, chunk: *Chunk, offset: Offset) Offset {
        dis.print("{d:0>4}", .{offset});

        const instruction: OpCode = @enumFromInt(chunk.code.items[offset]);

        return switch (instruction) {
            .OP_RETURN => dis.simpleInstruction(@tagName(instruction), offset),
            else => blk: {
                dis.print("Unknown opcode {s}\n", .{@tagName(instruction)});
                break :blk 0;
            },
        };
    }

    fn simpleInstruction(dis: *Disassembler, name: []const u8, offset: Offset) Offset {
        dis.print("{s:>15}\n", .{name});
        return offset + 1;
    }
};


