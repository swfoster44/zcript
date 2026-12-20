const std = @import("std");
const Io = std.Io;

const zcript = @import("zcript");

const STDERR_SIZE = 1024;
const STDOUT_SIZE = 1024;
const READ_SIZE = 10240;
const READ_REMAINING = 9728;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();

    const args = try init.minimal.args.toSlice(arena);

    const io = init.io;
    const gpa = init.gpa;

    var stderr_buffer: [STDERR_SIZE]u8 = undefined;
    var stderr_file_writer = Io.File.stderr().writer(io, &stderr_buffer);
    const stderr = &stderr_file_writer.interface;

    var stdout_buffer: [STDOUT_SIZE]u8 = undefined;
    var stdout_file_writer = Io.File.stdout().writer(io, &stdout_buffer);
    const stdout = &stdout_file_writer.interface;

    if (args.len == 1) {
        var repl = zcript.Repl{ .gpa = gpa, .io = io };
        try repl.run();
        return;
    }

    var cli = zcript.Cli.init(gpa, io, stderr);
    defer cli.deinit();
    errdefer cli.deinit();

    try cli.parse(args);

    if (cli.tokens.len == 0) return;

    const fp = cli.filePath();
    if (std.mem.eql(u8, fp, "")) {
        return;
    }

    var file = try Io.Dir.cwd().openFile(io, fp, .{});
    defer file.close(io);
    errdefer file.close(io);

    var read_buffer: [READ_SIZE]u8 = undefined;
    var file_reader = file.reader(io, &read_buffer);

    // freed by ast
    const source = try file_reader.interface.allocRemaining(
        gpa,
        .limited(READ_REMAINING),
    );

    var ast = try zcript.Ast.parse(gpa, source);
    defer ast.deinit(gpa);
    errdefer ast.deinit(gpa);

    if (ast.errors.len > 0) {
        try ast.renderParserErrors(gpa, stderr);
        return;
    }

    if (cli.debug()) {
        const string = try ast.render(gpa, false);
        defer gpa.free(string);
        errdefer gpa.free(string);

        try stdout.print("{s}\n\n", .{string});
        try stdout.flush();
    }

    var compiler = try zcript.Compiler.compile(gpa, &ast);
    defer compiler.deinit();
    errdefer compiler.deinit();

    if (compiler.ierror != null) {
        try compiler.renderCompilerErrors(stderr);
        return;
    }

    if (cli.debug()) try compiler.disassemble(arena, stdout);

    var globals = zcript.Vm.Globals.init(gpa);
    try globals.ensureTotalCapacity(zcript.Vm.MAX_GLOBALS);

    var vm = zcript.Vm{
        .constants = try compiler.constants.toOwnedSlice(gpa),
        .code = try compiler.code.toOwnedSlice(gpa),
        .chunks = try compiler.chunks.toOwnedSlice(gpa),
        .ip = 0,
        //Safety: will be set by run.
        .cur_chunk_slice = undefined,
        .stack = try zcript.Vm.Stack.initCapacity(gpa, zcript.Vm.STACK_SIZE),
        .writer = stdout,
        .gpa = gpa,
        .trace_execution = cli.trace(),
        .globals = globals,
        .ast = &ast,
    };
    defer vm.deinit();
    errdefer vm.deinit();

    const result = try vm.run();

    if (result != .ok) {
        try stderr.print("vm error: {s}\n", .{@tagName(result)});
        try stderr.flush();
    } else {
        try stdout.print("interperter status: {s}\n", .{@tagName(result)});
        try stdout.flush();
    }
}
