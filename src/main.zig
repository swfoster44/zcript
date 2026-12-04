const std = @import("std");
const Io = std.Io;

const zcript = @import("zcript");

pub fn main(init: std.process.Init) !void {

    // In order to do I/O operations need an `Io` instance.
    const io = init.io;

    const gpa = init.gpa;

    // Stdout is for the actual output of your application, for example if you
    // are implementing gzip, then only the compressed bytes should be sent to
    // stdout, not any debugging messages.
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_file_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout_writer = &stdout_file_writer.interface;

    var chunk = try zcript.Compiler.Chunk.initChunk(gpa);
    defer chunk.deinit(gpa);

    const constant = chunk.addConstant(1.2);
    try chunk.code.append(gpa, @intFromEnum(zcript.Compiler.OpCode.OP_CONSTANT));
    try chunk.code.append(gpa, constant);

    try chunk.code.append(gpa, @intFromEnum(zcript.Compiler.OpCode.OP_RETURN));


    var dis = zcript.Compiler.Disassembler{.writer = stdout_writer};

    dis.disassembleChunk(&chunk, "test");
}


