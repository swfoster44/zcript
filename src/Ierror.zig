const std = @import("std");
const Allocator = std.mem.Allocator;
const Ast = @import("Parser/Ast.zig");
const Token = @import("Parser/Token.zig");
const Ierror = @This();

ast: *Ast,
gpa: Allocator,

pub const Object = struct {
    tag: Tag,
    token: Ast.TokenIndex,

    pub const Tag = enum(u32) {

        // parser
        expected_let_keyword,
        expected_return_keyword,
        expected_identifier,
        expected_assign,
        expected_prefix,
        expected_infix,
        expected_semicolon,
        expected_lparen,
        expected_rparen,
        expected_lbrace,
        expected_rbrace,
        expected_expression,
        expected_print,
        unknown,
        not_prefix_operator,

        //compiler
        not_integer,
        not_boolean,
        type_mismatch,
        invalid_expression,
        ident_not_found,
        ident_exists,
        unknown_expression_statement,
    };
};

const Info = struct {
    position: Ast.Position,
    found: []const u8,
    code: []const u8,
};

pub fn errorInfo(ie: *Ierror, object: *Object) Info {
    const position = ie.ast.position(object.token);

    var code = ie.ast.source[position.begin_new_line..position.end_new_line];
    if (std.mem.eql(u8, code, "")) { // when there is no new lines in source
        code = ie.ast.source;
    }

    const tag = ie.ast.tokenTag(object.token);
    const token_lexeme = Token.lexeme(tag);
    const found = if (token_lexeme) |lexeme| lexeme else code;

    return .{
        .position = position,
        .found = found,
        .code = code,
    };
}

// caller owns string
pub fn compilerErrorString(ie: *Ierror, error_obj: *Object) ![]u8 {
    const info = ie.errorInfo(error_obj);

    const start = switch (error_obj.tag) {
        .type_mismatch => "type mismatch",
        .invalid_expression => "invalid expression",
        .ident_not_found => "identifier not found",
        .ident_exists => "identifier has already been declared",
        .unknown_expression_statement => "unknown expression and/or statement",
        else => "fuck",
    };

    switch (error_obj.tag) {
        .ident_exists,
        .ident_not_found,
        => {
            return ie.gpa.print(
                "compiler: {s} '{s}' line: {d} column: {d}\n  {s}",
                .{ start, info.found, info.position.line, info.position.column, info.code },
            );
        },

        else => {
            return ie.gpa.print(
                "compiler: {s} found: '{s}' line: {d} column: {d}\n  {s}",
                .{ start, info.found, info.position.line, info.position.column, info.code },
            );
        },
    }
}

pub fn parserErrorString(ie: *Ierror, error_obj: *Object) ![]u8 {
    const info = ie.errorInfo(error_obj);

    const expected = switch (error_obj.tag) {
        .expected_rbrace => "right brace",
        .expected_lbrace => "left brace",
        .expected_expression => "expression",
        .expected_rparen => "right parenthesis",
        .expected_lparen => "left parenthesis",
        .expected_return_keyword => "return keyword",
        .expected_let_keyword => "let keyword",
        .expected_semicolon => "semicolon",
        .expected_identifier => "identifier",
        .expected_assign => "assignment operator",
        .expected_prefix => "prefix",
        .expected_infix => "infix",
        .expected_print => "print statement",

        .unknown => {
            return ie.gpa.print("parser: unknown error found {s}", .{""});
        },

        else => return ie.gpa.print("parser: not a parser error: {s}\n", .{@tagName(error_obj.tag)}),
    };

    const fmt =
        \\parser expected: '{s}' found: '{s}' line: {d} column: {d}
        \\  {s}
    ;

    return ie.gpa.print(fmt, .{
        expected,
        info.found,
        info.position.line,
        info.position.column,
        info.code,
    });
}
