const std = @import("std");
const Io = std.Io;

const zcript = @import("zcript");

pub fn main(init: std.process.Init) !void {
    
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
  
    const io = init.io;
    const gpa = init.gpa;

    if (args.len == 1) {
        var repl = zcript.Repl{.gpa = gpa, .io = io};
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
    cli.parse(args);

    var file = Io.Dir.cwd().openFile(io, cli.filePath(), .{}) catch |err| {
            
        try cli.stderr.print("zcript: cannot open '{s}': {s}\n", .{ cli.filePath(), @errorName(err) });
        try cli.stderr.flush();
        std.process.exit(1);
    };
    defer file.close(io);

    var read_buffer: [10240]u8 = undefined;
    var file_reader = file.reader(io, &read_buffer);
    // freed by ast
    const source = try file_reader.interface.allocRemaining(gpa, .limited(9728));

    var ast = try zcript.Ast.parse(gpa, source);
    defer ast.deinit(gpa);

    if (ast.errors.len > 0) {
        try ast.renderParserErrors(gpa, stderr);
        ast.deinit(gpa);
        std.process.exit(1);
    }

    var compiler = try zcript.Compiler.compile(gpa, &ast);
    defer compiler.deinit();


    if (cli.debug()) compiler.disassemble(stdout);

     
    
    
    //In order to do I/O operations need an `Io` instance.
//
//    const gpa = init.gpa;
//
//    // Stdout is for the actual output of your application, for example if you
//    // are implementing gzip, then only the compressed bytes should be sent to
//    // stdout, not any debugging messages.
//    var stdout_buffer: [1024]u8 = undefined;
//    var stdout_file_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
//    const stdout_writer = &stdout_file_writer.interface;

    
}


