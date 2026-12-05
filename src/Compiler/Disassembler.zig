//pub const Disassembler = struct {
//    writer: *Io.Writer,
//
//    fn print(dis: Disassembler, comptime fmt: []const u8, args: anytype) void {
//        dis.writer.print(fmt, args) catch {
//            std.debug.panic("could not write disassembler", .{});
//        };
//
//        dis.writer.flush() catch {
//            std.debug.panic("could not flush disassembler", .{});
//        };
//    }
//
//    pub fn disassembleChunk(dis: *Disassembler, chunk: *Chunk, name: []const u8) void {
//        dis.print("== {s} ==\n", .{name});
//
//        var offset: Offset = 0;
//        while (offset < chunk.code.items.len) {
//            offset = dis.disassembleInstruction(chunk, offset);
//        }
//    }
//
//    fn disassembleInstruction(dis: *Disassembler, chunk: *Chunk, offset: Offset) Offset {
//        dis.print("{d:0>4}", .{offset});
//
//        const instruction: OpCode = @enumFromInt(chunk.code.items[offset]);
//
//        return switch (instruction) {
//            .OP_RETURN => dis.simpleInstruction(@tagName(instruction), offset),
//            else => blk: {
//                dis.print("Unknown opcode {s}\n", .{@tagName(instruction)});
//                break :blk 0;
//            },
//        };
//    }
//
//    fn simpleInstruction(dis: *Disassembler, name: []const u8, offset: Offset) Offset {
//        dis.print("{s:>15}\n", .{name});
//        return offset + 1;
//    }
//};
