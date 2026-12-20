const std = @import("std");
const Allocator = std.mem.Allocator;
const builtin = @import("builtin");
const Vm = @import("../Vm.zig");
const Compiler = @import("../Compiler.zig");

compiler: *Compiler,
offset: Offset,
cur_chunk_slice: *Vm.ChunkSlice,
arena: Allocator,
chunk_string: ChunkString,

const ChunkString = std.ArrayList(u8); // going with this so we can use Disassembler for testing.
const Disassembler = @This();
const Offset = usize;

pub fn init(arena: Allocator, compiler: *Compiler) Disassembler {
    return .{
        .compiler = compiler,
        .offset = 0,
        .cur_chunk_slice = undefined,
        .arena = arena,
        .chunk_string = .empty,
    };
}

fn addChunkString(dis: *Disassembler, comptime fmt: []const u8, args: anytype) void {
    const string = Allocator.print(dis.arena, fmt, args) catch {
        std.debug.panic("Could not print instruction, out of memory\n", .{});
    };

    dis.chunk_string.appendSlice(dis.arena, string) catch {
        std.debug.panic("could not append slice, out of memory\n", .{});
    };
}

fn addValue(dis: *Disassembler, val: *Vm.Value) void {
    if (builtin.is_test) {
        switch (val.*) {
            .int => |i| dis.addChunkString("{d}\n", .{i}),
            .float => |f| dis.addChunkString("{d:.2}\n", .{f}),
            .string => |s| dis.addChunkString("{s}\n", .{s}),
            .char => |c| {
                if (c == 0) {
                    dis.addChunkString("{s}\n", .{"nill"});
                } else {
                    dis.addChunkString("{c}\n", .{c});
                }
            },
            .boolean => |b| dis.addChunkString("{any}", .{b}),
        }
        return;
    }

    switch (val.*) {
        .int => |i| dis.addChunkString("{d:>5}\n", .{i}),
        .float => |f| dis.addChunkString("{d:>5.2}\n", .{f}),
        .string => |s| dis.addChunkString("{s:>5}\n", .{s}),
        .char => |c| {
            if (c == 0) {
                dis.addChunkString("{s:>5}", .{"nill"});
            } else {
                dis.addChunkString("{c:>5}", .{c});
            }
        },
        .boolean => |b| dis.addChunkString("{any:>5}", .{b}),
    }
}

fn addInstruction(dis: *Disassembler, opcode: Vm.OpCode) void {
    if (builtin.is_test) {
        dis.addChunkString("{s}\n", .{@tagName(opcode)});
        return;
    }

    dis.addChunkString("{d:0>4} {s:<15}\n", .{ dis.offset, @tagName(opcode) });
}

fn addInstructionValue(dis: *Disassembler, opcode: Vm.OpCode, val: *Vm.Value) void {
    // want the offset of the instruction not the value;

    if (builtin.is_test) {
        dis.addChunkString("{s}\n", .{@tagName(opcode)});
    } else {
        dis.addChunkString("{d:0>4} {s:<15}", .{ dis.offset - 1, @tagName(opcode) });
    }

    dis.addValue(val);
}

pub fn disassemble(dis: *Disassembler, chunk_slice: *Vm.ChunkSlice) []u8 {
    dis.cur_chunk_slice = chunk_slice;
    dis.disassembleChunk();
    dis.cur_chunk_slice = undefined;
    return dis.chunk_string.toOwnedSlice(dis.arena) catch {
        std.debug.panic("could not render chunk string, out of memory\n", .{});
    };
}

fn disassembleChunk(dis: *Disassembler) void {
    while (dis.offset != dis.cur_chunk_slice.code.len) {
        switch (dis.instruction()) {
            .RETURN => |name| dis.addInstruction(name),

            .ASSIGN => |name| {
                dis.addInstruction(name);
            },

            .IDENT => |name| {
                var ident = dis.value();
                dis.addInstructionValue(name, &ident);
            },

            .CONSTANT => |name| {
                var val = dis.value();
                dis.addInstructionValue(name, &val);
            },

            .PRINT,
            .EQUAL,
            .GREATER,
            .LESS,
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
                dis.addInstruction(opcode);
            },
        }
    }

    dis.offset = 0;
    if (!builtin.is_test) dis.addChunkString("\n", .{});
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
