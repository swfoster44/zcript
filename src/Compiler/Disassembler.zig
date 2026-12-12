const std = @import("std");
const testing = std.testing;
const Io = std.Io;
const Vm = @import("../Vm.zig");
const Compiler = @import("../Compiler.zig");
const Ast = @import("../Parser/Ast.zig");

writer: *Io.Writer,
compiler: *Compiler,
offset: Offset,
cur_chunk_slice: Vm.ChunkSlice,

const Disassembler = @This();
const Offset = usize;

fn print(dis: Disassembler, comptime fmt: []const u8, args: anytype) void {
    dis.writer.print(fmt, args) catch {
        std.debug.panic("could not write disassembler", .{});
    };

    dis.writer.flush() catch {
        std.debug.panic("could not flush disassembler", .{});
    };
}

fn printValue(dis: Disassembler, val: *Vm.Value) void {
    switch (val.*) {
        .int => |i| dis.print("{d:>5}\n", .{i}),
        .float => |f| dis.print("{d:>5.2}\n", .{f}),
        .string => |s| dis.print("{s:>5}\n", .{s}),
    }
}

fn printInstruction(dis: Disassembler, opcode: Vm.OpCode) void {
    dis.print("{d:0>4} {s:<15}\n", .{ dis.offset, @tagName(opcode)});
}

fn printInstructionValue(dis: Disassembler, opcode: Vm.OpCode, val: *Vm.Value) void {
    // want the offset of the instruction not the value;
    dis.print("{d:0>4} {s:<15}", .{dis.offset - 1, @tagName(opcode)});
    dis.printValue(val);
}

pub fn disassemble(dis: *Disassembler, name: []const u8) void {
    dis.print("== {s} ==\n", .{name});

    for (dis.compiler.chunks.items) |chunk| {
        var c: Vm.Chunk = chunk;
        dis.cur_chunk_slice = dis.compiler.chunkSlice(&c);
        dis.disassembleChunk();
    }
}

fn disassembleChunk(dis: *Disassembler) void {
    
    sw: switch (dis.instruction()) {
        .RETURN => |name| dis.printInstruction(name),
        
        .ASSIGN => |name| {
            dis.printInstruction(name);
            continue :sw dis.instruction();
        },

        .IDENT => |name| {
            var ident = dis.value();
            dis.printInstructionValue(name, &ident);
            continue :sw dis.instruction();
        },

        .CONSTANT => |name| {
            var val = dis.value();
            dis.printInstructionValue(name, &val); 
            continue :sw dis.instruction();
        },

        .ADD,
        .SUBTRACT,
        .MULTIPLY,
        .DIVIDE,
        .NEGATE,
        .NILL,
        .NOT,
        .TRUE,
        .FALSE,
        => |opcode| {
            dis.printInstruction(opcode);
            continue :sw dis.instruction();
        },

        else => {},
    }

    dis.offset = 0;
    dis.print("\n", .{});
}

fn value(dis: *Disassembler) Vm.Value {
    const index: usize = @intCast(dis.cur_chunk_slice.code[dis.offset]);
    const v = dis.cur_chunk_slice.constants[index];
    dis.offset += 1;
    return v;
}

fn instruction(dis: *Disassembler) Vm.OpCode {
    const instr: Vm.OpCode = @fromBackingInt(dis.cur_chunk_slice.code[dis.offset]);
    dis.offset += 1;
    return instr;
}

fn simpleInstruction(dis: *Disassembler, name: []const u8) void {
    dis.print("{s:>15}\n", .{name});

}

test "Disassembler" {
    const io = testing.io;

    var buffer: [64]u8 = undefined;
    const stderr = try io.lockStderr(&buffer, null);
    defer io.unlockStderr();
    const writer = &stderr.file_writer.interface;

    const source = 
    \\let x = true; 
    \\let y = -3;
    \\let z = x + y - 1;
    \\let a = 1 * (3 / 2);
    \\let b = 1 ^ 6;
    ;

    var ast = try Ast.parse(testing.allocator, source);
    defer ast.deinit(testing.allocator);
    var compiler = try Compiler.compile(testing.allocator, &ast);
    defer compiler.deinit();
    
    compiler.disassemble(writer);
}
