const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const Ast = @import("Ast.zig");
const Ierror = @import("Ierror.zig");

const Repl = @This();

gpa: Allocator,
io: Io,

pub fn run(self: Repl) !void {
    var in_buffer: [4096]u8 = undefined;
    var out_buffer: [4096]u8 = undefined;

    var file_reader = Io.File.stdin().reader(self.io, &in_buffer);
    const in = &file_reader.interface;

    var file_writer = Io.File.stdout().writer(self.io, &out_buffer);
    const out = &file_writer.interface;

    while (true) {
        try out.writeAll(">> ");
        try out.flush(); // prompts must be flushed before blocking on input

        const maybe_line = in.takeDelimiter('\n') catch |err| switch (err) {
            error.StreamTooLong => {
                try out.writeAll("error: line too long\n");
                continue;
            },
            else => return err,
        };
        const line = maybe_line orelse break; // EOF (Ctrl-D)
        const source = std.mem.trim(u8, line, " \t\r");
        if (source.len == 0) continue;

        var ast = try Ast.parse(self.gpa, source);
        defer ast.deinit(self.gpa);

        if (ast.errors.len != 0) {
            try ast.renderParserErrors(self.gpa, out);
            try out.flush();
            continue;
        }


        const result = ev.eval() catch |err| {
            try out.print("eval error: {s}\n", .{@errorName(err)});
            try out.flush();
            continue;
        };
        try printObject(out, &ev, &ast, result, self.gpa);
        try out.flush();
    }

    try out.writeAll("\n");
    try out.flush();
}

fn printObject(
    out: *Io.Writer,
    ev: *Evaluator,
    ast: *Ast,
    object: Evaluator.Object,
    gpa: Allocator,
) !void {
    switch (object.val) {
        .int => |n| try out.print("{d}\n", .{n}),
        .boolean => |b| try out.print("{s}\n", .{if (b) "true" else "false"}),
        .nill => try out.print("null\n", .{}),
        .ident => |name| try out.print("{s}\n", .{name}),
        .@"return" => |index| {
            try printObject(out, ev, ast, ev.objects.items[@intFromEnum(index)], gpa);
        },
        .@"error" => |error_object| {
            var mutable_error = error_object;
            var ie = Ierror{ .ast = ast, .gpa = gpa };
            const message = try ie.evaluatorErrorString(&mutable_error);
            defer gpa.free(message);
            try out.print("{s}\n", .{message});
        },
    }
}
