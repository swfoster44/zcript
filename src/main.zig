const std = @import("std");
const Io = std.Io;

const zcript = @import("zcript");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();

    const args = try init.minimal.args.toSlice(arena);

    const io = init.io;
    const gpa = init.gpa;

    if (args.len == 1) {
        var repl = zcript.Repl{ .gpa = gpa, .io = io };
        try repl.run();
        return;
    }

    var stderr_buffer: [1024]u8 = undefined;
    var stderr_file_writer = Io.File.stderr().writer(io, &stderr_buffer);
    const stderr = &stderr_file_writer.interface;

    var stdout_buffer: [1024]u8 = undefined;
    var stdout_file_writer = Io.File.stdout().writer(io, &stdout_buffer);
    const stdout = &stdout_file_writer.interface;

    var cli = zcript.Cli.init(gpa, io, stderr);
    defer cli.deinit();

    if (cli.parse(args) == null) {
        return;
    }

    const fp = cli.filePath();
    if (std.mem.eql(u8, fp, "")) {
        return;
    }

    var file = Io.Dir.cwd().openFile(io, fp, .{}) catch |err| {
        try cli.stderr.print("zcript: cannot open '{s}': {s}\n", .{ fp, @errorName(err) });
        try cli.stderr.flush();
        std.process.exit(1);
    };
    errdefer file.close(io);

    var read_buffer: [10240]u8 = undefined;
    var file_reader = file.reader(io, &read_buffer);
    // freed by ast
    const source = try file_reader.interface.allocRemaining(gpa, .limited(9728));
    file.close(io);

    var ast = try zcript.Ast.parse(gpa, source);
    defer ast.deinit(gpa);

    //TODO: need to free the above objects before exiting.
    if (ast.errors.len > 0) {
        try ast.renderParserErrors(gpa, stderr);
        ast.deinit(gpa);
        std.process.exit(1);
    }

    if (cli.debug()) {
        const string = try ast.render(gpa, false);
        defer gpa.free(string);
        try stdout.print("{s}\n\n", .{string});
        try stdout.flush();
    }

    var compiler = try zcript.Compiler.compile(gpa, &ast);
    defer compiler.deinit();

    if (cli.debug()) compiler.disassemble(arena, stdout);

    const arr: [zcript.Vm.STACK_SIZE]zcript.Vm.Value = undefined;

    var vm = zcript.Vm{
        .constants = try compiler.constants.toOwnedSlice(gpa),
        .code = try compiler.code.toOwnedSlice(gpa),
        .chunks = try compiler.chunks.toOwnedSlice(gpa),
        .ip = 0,
        .cur_chunk_slice = undefined,
        .stack = .{
            .top = 0,
            .arr = arr,
        },
        .writer = stderr,
        .gpa = gpa,
    };
    defer vm.deinit();

    try vm.run();
}
