const std = @import("std");
const Io = std.Io;
const testing = std.testing;
const Compiler = @import("../Compiler.zig");
const Ast = @import("../Parser/Ast.zig");

test "let_statement" {
    const expected1 =
        \\CONSTANT
        \\1
        \\IDENT
        \\x
        \\ASSIGN
        \\RETURN
    ;

    try testByteCode("let x = 1;", expected1);
}

fn testByteCode(source: []const u8, expected: []const u8) !void {
    try testCompiler(source, expected, .ByteCode);
}

const TestType = enum(u2) {
    ByteCode,
};

fn testCompiler(source: []const u8, expected: []const u8, test_type: TestType) !void {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();

    var ast = try Ast.parse(testing.allocator, source);
    defer ast.deinit(testing.allocator);

    if (ast.errors.len > 0) {
        var stderr_buffer: [1024]u8 = undefined;
        var stderr_file_writer = Io.File.stderr().writer(testing.io, &stderr_buffer);
        const stderr = &stderr_file_writer.interface;

        try ast.renderParserErrors(testing.allocator, stderr);
        ast.deinit(testing.allocator);
        std.process.exit(1);
    }

    var compiler = try Compiler.compile(testing.allocator, &ast);
    defer compiler.chunks.deinit(testing.allocator);
    defer compiler.constants.deinit(testing.allocator);
    defer compiler.code.deinit(testing.allocator);

    errdefer compiler.chunks.deinit(testing.allocator);
    errdefer compiler.constants.deinit(testing.allocator);
    errdefer compiler.code.deinit(testing.allocator);

    switch (test_type) {
        .ByteCode => {
            const arena_alloc = arena.allocator();
            const byte_code = try compiler.disassemble2(arena_alloc);
            try testing.expectEqualStrings(
                expected,
                std.mem.trimEnd(u8, byte_code, "\n"),
            );
        },
    }
}
