const std = @import("std");
const Io = std.Io;

const zcript = @import("zcript");

pub fn main(init: std.process.Init) !void {

    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    
    if (args.len == 2) {
        
    }

    const io = init.io;
    const gpa = init.gpa;
    
    if (args.len == 2) {
        const file_path = args[1];

        var file = Io.Dir.cwd().openFile(io, file_path, .{}) catch |err| {
            var stderr_buffer: [1024]u8 = undefined;
            var stderr_file_writer = Io.File.stderr().writer(io, &stderr_buffer);
            const stderr = &stderr_file_writer.interface;
            try stderr.print("zcript: cannot open '{s}': {s}\n", .{ file_path, @errorName(err) });
            try stderr.flush();
            std.process.exit(1);
        };
        defer file.close(io);

        var read_buffer: [4096]u8 = undefined;
        var file_reader = file.reader(io, &read_buffer);
        const source = try file_reader.interface.allocRemaining(arena, .unlimited);
  

        var ast = try zcript.Ast.parse(gpa, source);
        defer ast.deinit(gpa);
    } else {
        var repl = zcript.Repl{.gpa = gpa, .io = io};
        try repl.run();
    } 
    
    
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


