const std = @import("std");
const Token = @import("Token.zig");

source: []const u8,
position: usize,
read_position: usize,
cur_char: u8,

const Lexer = @This();

pub fn init(source: []const u8) Lexer {
    var l = Lexer{
        .source = source,
        .position = 0,
        .read_position = 0,
        .cur_char = undefined,
    };

    l.readChar();

    return l;
}

pub fn readChar(lexer: *Lexer) void {
    if (lexer.read_position >= lexer.source.len) {
        lexer.cur_char = 0;
    } else {
        lexer.cur_char = lexer.source[lexer.read_position];
    }

    lexer.position = lexer.read_position;
    lexer.read_position += 1;
}

pub fn peek(lexer: *Lexer) u8 {
    if (lexer.read_position >= lexer.source.len) return 0;

    return lexer.source[lexer.read_position];
}

pub fn backup(lexer: *Lexer) void {
    lexer.position -= 1;
    lexer.read_position -= 1;
}

pub fn createToken(lexer: Lexer, t: Token.Tag, start: usize) Token {
    return Token{
        .tag = t,
        .location = .{
            .start = start,
            .end = lexer.read_position,
        },
    };
}

pub fn nextToken(lexer: *Lexer) Token {
    var start = lexer.position;

    const token_type = sw: switch (lexer.cur_char) {
        '\n',
        '\t',
        '\r',
        ' ',
        => {
            lexer.readChar();
            start = lexer.position;

            continue :sw lexer.cur_char;
        },

        '=' => blk: {
            switch (lexer.peek()) {
                '=' => {
                    lexer.readChar();
                    break :blk Token.Tag.equal;
                },
                0 => break :blk Token.Tag.eof,
                else => break :blk Token.Tag.assign,
            }
        },
        ';' => .semicolon,
        '(' => .lparen,
        ')' => .rparen,
        ',' => .comma,
        '+' => .plus,
        '-' => .minus,
        '{' => .lbrace,
        '}' => .rbrace,
        '!' => blk: {
            switch (lexer.peek()) {
                '=' => {
                    lexer.readChar();
                    break :blk Token.Tag.not_equal;
                },
                0 => break :blk Token.Tag.eof,
                else => break :blk Token.Tag.bang,
            }
        },
        '<' => .less_than,
        '>' => .greater_than,

        '*' => .asterix,
        '/' => .slash,

        '.' => blk: {
            switch (lexer.peek()) {
                '0'...'9' => {
                    lexer.readChar();
                    continue :sw lexer.cur_char;
                },
                0 => break :blk Token.Tag.eof,
                else => break :blk Token.Tag.period,
            }
        },

        'a'...'z',
        'A'...'Z',
        => blk: {
            lexer.readChar();

            ks: switch (lexer.cur_char) {
                'a'...'z',
                'A'...'Z',
                '_',
                '0'...'9',
                => {
                    lexer.readChar();
                    continue :ks lexer.cur_char;
                },

                else => lexer.backup(),
            }

            if (lexer.keyWords(start)) |t| {
                break :blk t;
            }

            break :blk Token.Tag.ident;
        },

        '0'...'9' => blk: {
            var t: Token.Tag = undefined;

            switch (lexer.position) {
                0 => {
                    switch (lexer.cur_char) {
                        '.' => t = .float,
                        else => t = .int,
                    }
                },

                else => {
                    switch (lexer.source[lexer.position - 1]) {
                        '.' => t = .float,
                        else => t = .int,
                    }
                },
            }

            lexer.readChar();

            ns: switch (lexer.cur_char) {
                '0'...'9' => {
                    lexer.readChar();
                    continue :ns lexer.cur_char;
                },
                '.' => {
                    t = .float;
                    lexer.readChar();
                    continue :ns lexer.cur_char;
                },

                else => lexer.backup(),
            }

            break :blk t;
        },

        0 => return lexer.createToken(.eof, start),

        else => .illegal,
    };

    const token = lexer.createToken(token_type, start);

    lexer.readChar();

    return token;
}

pub fn numbers(lexer: *Lexer, start: usize) ?Token.Tag {
    _ = lexer.source[start..lexer.position];
}

pub inline fn checkKeyWord(
    lexer: *Lexer,
    t: Token.Tag,
    new_start: usize,
    remaining: []const u8,
) ?Token.Tag {
    const result = std.mem.eql(
        u8,
        lexer.source[new_start..lexer.read_position],
        remaining,
    );

    if (result) return t else return null;
}

pub fn keyWords(lexer: *Lexer, start: usize) ?Token.Tag {
    const literal = lexer.source[start..lexer.read_position];

    switch (literal[0]) {
        'e' => {
            if (1 >= literal.len) return null; // an identifier
            return lexer.checkKeyWord(.keyword_else, start + 1, "lse");
        },

        'f' => {
            if (1 >= literal.len) return null; // an identifier

            switch (literal[1]) {
                'a' => return lexer.checkKeyWord(.keyword_false, start + 2, "lse"),
                'n' => return lexer.checkKeyWord(.keyword_function, start + 2, ""),
                else => return null,
            }
        },

        'i' => {
            if (1 >= literal.len) return null; // an identifier
            return lexer.checkKeyWord(.keyword_if, start + 1, "f");
        },

        'l' => {
            if (1 >= literal.len) return null; // an identifier
            return lexer.checkKeyWord(.keyword_let, start + 1, "et");
        },

        't' => {
            if (1 >= literal.len) return null; // an identifier
            return lexer.checkKeyWord(.keyword_true, start + 1, "rue");
        },

        'r' => {
            if (1 >= literal.len) return null; // an identifier
            return lexer.checkKeyWord(.keyword_return, start + 1, "eturn");
        },

        else => return null,
    }
}

test {
    const testing = std.testing;

    const source =
        \\=
        \\;
        \\(
        \\)
        \\+
        \\{
        \\}
        \\fn
        \\let
        \\100
        \\1
        \\4.2
        \\.01
        \\.
        \\else
        \\if
        \\true
        \\return
        \\==
        \\!=
    ;

    const Expect = struct {
        string: []const u8,
        type: Token.Tag,
    };

    const expected = [_]Expect{
        Expect{ .string = "=", .type = .assign },
        Expect{ .string = ";", .type = .semicolon },
        Expect{ .string = "(", .type = .lparen },
        Expect{ .string = ")", .type = .rparen },
        Expect{ .string = "+", .type = .plus },
        Expect{ .string = "{", .type = .lbrace },
        Expect{ .string = "}", .type = .rbrace },
        Expect{ .string = "fn", .type = .keyword_function },
        Expect{ .string = "let", .type = .keyword_let },
        Expect{ .string = "100", .type = .int },
        Expect{ .string = "1", .type = .int },
        Expect{ .string = "4.2", .type = .float },
        Expect{ .string = ".01", .type = .float },
        Expect{ .string = ".", .type = .period },
        Expect{ .string = "else", .type = .keyword_else },
        Expect{ .string = "if", .type = .keyword_if },
        Expect{ .string = "true", .type = .keyword_true },
        Expect{ .string = "return", .type = .keyword_return },
        Expect{ .string = "==", .type = .equal },
        Expect{ .string = "!=", .type = .not_equal },
    };

    var lexer = Lexer.init(source);

    var i: usize = 0;

    while (i < expected.len) {
        const token = lexer.nextToken();
        const literal = lexer.source[token.location.start..token.location.end];
        try testing.expectEqualStrings(expected[i].string, literal);
        try testing.expectEqual(expected[i].type, token.tag);

        i += 1;
    }

    const eof_token = lexer.nextToken();
    try testing.expectEqual(eof_token.tag, .eof);
}
