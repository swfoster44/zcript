const std = @import("std");
const testing = std.testing;
const io = testing.io;
const Ast = @import("Ast.zig");
const Ierror = @import("../Ierror.zig");

test "let statement" {
    try testParse("let x = 5;");
    try testParse("let x = 5 + 1;");
    try testParse("let x = 5 + a;");
    try testParse("let x = fn(x) {x + 1};");
    try testParse("let x = add(x, y);");
}

test "return statement" {
    try testParse("return 0;");
    try testParse("return x + 1;");
    //try testParse("return (x + 1);");
}

test "print statement" {}

test "prefix expressions" {
    try testParse("-8");
    try testParse("!true");
    try testParse("!false");
}

test "infix expressions" {
    try testParse("1 + 1");
    try testParse("1 + 1 + 1");
}

test "precedence/grouped" {
    try testParsePrecedence("-3", "(-3)");
    try testParsePrecedence("-a * b", "((-a) * b)");
    try testParsePrecedence("!-a", "(!(-a))");
    try testParsePrecedence("a + b + c", "((a + b) + c)");
    try testParsePrecedence("a + b - c", "((a + b) - c)");
    try testParsePrecedence("a + b / c", "(a + (b / c))");
    try testParsePrecedence("(5 + 5) * 2", "((5 + 5) * 2)");
    try testParsePrecedence("a + add(b * c) + d", "((a + add((b * c))) + d)");
}

test "if" {
    try testParse("if (x == 1) {x}");
    try testParse("if (x > y) {x} else {y}");
}

test "function literal" {
    try testParse("fn(x) {x + 1}");
    try testParse("fn(x, y) {x + y}");
    try testParse("fn() {1}");
}

test "function call" {
    try testParse("add()");
    try testParse("add(x)");
    try testParse("add(x, y)");
    try testParse("add(x, y, z)");
    try testParse("add(1)");
    try testParse("add(-3)");
    try testParse("add(x + y)");
    try testParse("add(x * y)");
}

test "errors" {
    try testParseError(
        "if {x > y) {x}\nelse {y}\n",
        "expected: 'left parenthesis' found: '{' line: 1 column: 4\n  if {x > y) {x}",
    );

    try testParseError(
        "if (x > y} {x}\nelse {y}\n",
        "expected: 'right parenthesis' found: '}' line: 1 column: 10\n  if (x > y} {x}",
    );

    //    try testParseError(
    //        "if (x > y) (x}\nelse {y}\n",
    //        "expected: 'left brace' found: '(' line: 1 column: 12\n  if (x > y} {x}",
    //    );
}

fn testParseError(source: []const u8, expected: []const u8) !void {
    const gpa = testing.allocator;
    var ast = try Ast.parse(gpa, source);
    defer ast.deinit(gpa);

    var ierror = Ierror{ .ast = &ast, .gpa = gpa };

    testing.expectEqual(1, ast.errors.len) catch |err| {
        for (ast.errors) |value| {
            var object = value;
            const string = try ierror.parserErrorString(&object);
            testing.failPrint("------------------------------------------\n", .{});
            testing.failPrint("{s}\n", .{string});
            testing.failPrint("------------------------------------------\n", .{});

            defer gpa.free(string);
        }

        return err;
    };

    var error_object = ast.errors[0];

    //tmp code
    //const pos = ast.position(error_object.token);
    //std.debug.print("pos: {any}\n", .{pos});

    const string = try ierror.parserErrorString(&error_object);
    defer gpa.free(string);

    try testing.expectEqualStrings(expected, string);
}

fn testParsePrecedence(source: []const u8, expected: []const u8) !void {
    try testParserAll(source, expected, true);
}

fn testParse(source: []const u8) !void {
    try testParserAll(source, "", false);
}

fn testParserAll(
    source: []const u8,
    expected: []const u8,
    precedence: bool,
) !void {
    var buffer: [64]u8 = undefined;
    const stderr = try io.lockStderr(&buffer, null);
    defer io.unlockStderr();
    const writer = &stderr.file_writer.interface;

    const gpa = testing.allocator;
    var ast = try Ast.parse(gpa, source);
    defer ast.deinit(gpa);

    testing.expectEqual(0, ast.errors.len) catch |err| {
        try ast.renderParserErrors(gpa, writer);
        return err;
    };

    const string = try ast.render(gpa, precedence);
    defer gpa.free(string);

    if (expected.len > 0) {
        try testing.expectEqualStrings(expected, string);
    } else if (expected.len == 0) {
        try testing.expectEqualStrings(source, string);
    } else {
        testing.failPrint("uhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh", .{});
        try testing.expect(false);
    }
}
