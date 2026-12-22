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
        ExpectedLetKeyword,
        ExpectedReturnKeyword,
        ExpectedIdentifier,
        ExpectedAssign,
        ExpectedPrefix,
        ExpectedInfix,
        ExpectedSemicolon,
        ExpectedLparen,
        ExpectedRparen,
        ExpectedLbrace,
        ExpectedRbrace,
        ExpectedExpression,
        ExpectedPrint,
        Unknown,
        NotPrefixOperator,

        //compiler
        NotInteger,
        NotBoolean,
        TypeMismatch,
        InvalidExpression,
        IdentNotFound,
        IdentExists,
        UnknownExpressionStatement,

        //VM
        NotANumber,
        NotABinaryOperator,
        NotABoolean,
        NotFalsifiable,
        StackEmpty,
        NotIdentifier,
    };
};

const Info = struct {
    line: usize,
    column: usize,
    found: []const u8,
    code: []const u8,
};

pub fn errorInfo(ie: *Ierror, object: *Object) Info {
    //const position = ie.ast.position(object.token);
    const line = ie.ast.tokenContext(object.token);

    //    var code = ie.ast.source[position.begin_new_line..position.end_new_line];
    //    if (std.mem.eql(u8, code, "")) { // when there is no new lines in source
    //        code = ie.ast.source;
    //    }

    const tag = ie.ast.tokenTag(object.token);
    const token_lexeme = Token.lexeme(tag);
    const found = if (token_lexeme) |lexeme| lexeme else line;

    return .{
        .line = ie.ast.tokens.items(.location)[object.token].line,
        .column = ie.ast.tokens.items(.location)[object.token].column,
        .found = found,
        .code = line,
    };
}

pub fn virtualMachineErrorString(ie: *Ierror, error_obj: *Object) []u8 {
    const info = ie.errorInfo(error_obj);

    const msg = switch (error_obj.tag) {
        .NotNumber => "Operand must be a number.",
        .NotBinaryOperator => "Invalid binary operation.",
        .NotBoolean => "Value is not a boolean",
        .NotFalsifiable => "Value is not falsifiable",
        .NotIdentifier => "value is not a identifier",
        .StackEmpty => "stack is empty",
        else => "unknown error",
    };

    switch (error_obj.tag) {
        .NotNumber,
        .NotIdentifier,
        .NotBoolean,
        .NotFalsifiable,
        .NotBinaryOperator,
        => {
            return ie.gpa.print(
                "vm: {s} '{s}' line: {d} column: {d}\n  {s}",
                .{ msg, info.found, info.line, info.column, info.code },
            );
        },

        .StackEmpty => {
            return ie.gpa.print("vm: {s}\n", .{msg});
        },

        else => {
            return ie.gpa.print(
                "vm: {s} found: '{s}' line: {d} column: {d}\n  {s}",
                .{ msg, info.found, info.line, info.column, info.code },
            );
        },
    }
}

// caller owns string
pub fn compilerErrorString(ie: *Ierror, error_obj: *Object) ![]u8 {
    const info = ie.errorInfo(error_obj);

    const start = switch (error_obj.tag) {
        .TypeMismatch => "type mismatch",
        .InvalidExpression => "invalid expression",
        .IdentNotFound => "identifier not found",
        .IdentExists => "identifier has already been declared",
        .UnknownExpressionStatement => "unknown expression and/or statement",
        else => "fuck",
    };

    switch (error_obj.tag) {
        .IdentExists,
        .IdentNotFound,
        => {
            return ie.gpa.print(
                "compiler: {s} '{s}' line: {d} column: {d}\n  {s}",
                .{ start, info.found, info.line, info.column, info.code },
            );
        },

        else => {
            return ie.gpa.print(
                "compiler: {s} found: '{s}' line: {d} column: {d}\n  {s}",
                .{ start, info.found, info.line, info.column, info.code },
            );
        },
    }
}

pub fn parserErrorString(ie: *Ierror, error_obj: *Object) ![]const u8 {
    const info = ie.errorInfo(error_obj);

    const expected = switch (error_obj.tag) {
        .ExpectedRbrace => "right brace",
        .ExpectedLbrace => "left brace",
        .ExpectedExpression => "expression",
        .ExpectedRparen => "right parenthesis",
        .ExpectedLparen => "left parenthesis",
        .ExpectedReturnKeyword => "return keyword",
        .ExpectedLetKeyword => "let keyword",
        .ExpectedSemicolon => "semicolon",
        .ExpectedIdentifier => "identifier",
        .ExpectedAssign => "assignment operator",
        .ExpectedPrefix => "prefix",
        .ExpectedInfix => "infix",
        .ExpectedPrint => "print statement",

        .Unknown => {
            return ie.gpa.print("parser: unknown error found {s}", .{""});
        },

        else => return ie.gpa.print("parser: not a parser error: {s}\n", .{@tagName(error_obj.tag)}),
    };

    const fmt = "parser expected: '{s}' found: '{s}' line: {d} column: {d}\n\t{s}";

    const untrimmed_string = try ie.gpa.print(fmt, .{
        expected,
        info.found,
        info.line,
        info.column,
        info.code,
    });

    defer ie.gpa.free(untrimmed_string);
    return std.mem.trimEnd(u8, untrimmed_string, "\n");
}
