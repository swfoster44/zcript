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

    const result = try zcript.Vm.run(
        gpa,
        arena,
        source,
        stderr,
        stdout,
        cli.trace(),
        cli.debug(),
    );

    if (result != .Ok) {
        try stderr.print("vm error: {s}\n", .{@tagName(result)});
        try stderr.flush();
    } else {
        try stdout.print("interperter status: {s}\n", .{@tagName(result)});
        try stdout.flush();
    }
}
