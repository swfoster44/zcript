const std = @import("std");
const Token = @import("Token.zig");

source: []const u8,
position: usize,
read_position: usize,
line: usize,
column: usize,
cur_char: u8,

const Lexer = @This();

pub fn init(source: []const u8) Lexer {
    var l = Lexer{
        .source = source,
        .position = 0,
        .read_position = 0,
        //safety: this will be set by the call to l.readChar();
        .cur_char = undefined,
        .column = 0,
        .line = 1,
    };

    l.readChar();

    return l;
}

fn readChar(lexer: *Lexer) void {
    if (lexer.read_position >= lexer.source.len) {
        lexer.cur_char = 0;
    } else {
        lexer.cur_char = lexer.source[lexer.read_position];
    }

    lexer.column += 1;
    lexer.position = lexer.read_position;
    lexer.read_position += 1;
}

fn peek(lexer: *Lexer) u8 {
    if (lexer.read_position >= lexer.source.len) return 0;

    return lexer.source[lexer.read_position];
}

//TODO: Account for lines
fn backup(lexer: *Lexer) void {
    lexer.column -= 1;
    lexer.position -= 1;
    lexer.read_position -= 1;
}

fn createToken(lexer: Lexer, t: Token.Tag, start: usize) Token {
    const length = lexer.read_position - start;

    return Token{
        .tag = t,
        .location = .{
            .offset = start,
            .line = lexer.line,
            .len = length,
            .column = lexer.column - length + 1,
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
        => |wsp| {
            if (wsp == '\n') {
                lexer.line += 1;
                lexer.column = 0;
            }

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

            //safety: set by the following switch statement
            var t: Token.Tag = undefined;

            // t will always be set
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

inline fn checkKeyWord(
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

fn keyWords(lexer: *Lexer, start: usize) ?Token.Tag {
    const literal = lexer.source[start..lexer.read_position];

    if (1 >= literal.len) return null; // an identifier

    return switch (literal[0]) {
        'e' => lexer.checkKeyWord(.keyword_else, start + 1, "lse"),
        'n' => lexer.checkKeyWord(.keyword_nill, start + 1, "ill"),

        'f' => blk: {
            switch (literal[1]) {
                'a' => break :blk lexer.checkKeyWord(.keyword_false, start + 2, "lse"),
                'n' => break :blk lexer.checkKeyWord(.keyword_function, start + 2, ""),
                else => break :blk null,
            }
        },

        'i' => lexer.checkKeyWord(.keyword_if, start + 1, "f"),
        'l' => lexer.checkKeyWord(.keyword_let, start + 1, "et"),
        't' => lexer.checkKeyWord(.keyword_true, start + 1, "rue"),
        'r' => lexer.checkKeyWord(.keyword_return, start + 1, "eturn"),
        'p' => lexer.checkKeyWord(.keyword_print, start + 1, "rint"),

        else => null,
    };
}

test {
    const testing = std.testing;

    const source =
        \\let x = 1
        \\false
        \\true
        \\y = 2
        \\if {x > y) {x}
        \\)
    ;

    const Expect = struct {
        string: []const u8,
        tag: Token.Tag,
        line: usize,
        col: usize,
    };

    const expected = [_]Expect{
        Expect{ .string = "let", .tag = .keyword_let, .line = 1, .col = 1 },
        Expect{ .string = "x", .tag = .ident, .line = 1, .col = 5 },
        Expect{ .string = "=", .tag = .assign, .line = 1, .col = 7 },
        Expect{ .string = "1", .tag = .int, .line = 1, .col = 9 },

        Expect{ .string = "false", .tag = .keyword_false, .line = 2, .col = 1 },
        Expect{ .string = "true", .tag = .keyword_true, .line = 3, .col = 1 },

        Expect{ .string = "y", .tag = .ident, .line = 4, .col = 1 },
        Expect{ .string = "=", .tag = .assign, .line = 4, .col = 3 },
        Expect{ .string = "2", .tag = .int, .line = 4, .col = 5 },

        Expect{ .string = "if", .tag = .keyword_if, .line = 5, .col = 1 },
        Expect{ .string = "{", .tag = .lbrace, .line = 5, .col = 4 },
        Expect{ .string = "x", .tag = .ident, .line = 5, .col = 5 },
        Expect{ .string = ">", .tag = .greater_than, .line = 5, .col = 7 },
        Expect{ .string = "y", .tag = .ident, .line = 5, .col = 9 },
        Expect{ .string = ")", .tag = .rparen, .line = 5, .col = 10 },
        Expect{ .string = "{", .tag = .lbrace, .line = 5, .col = 12 },
        Expect{ .string = "x", .tag = .ident, .line = 5, .col = 13 },
        Expect{ .string = "}", .tag = .rbrace, .line = 5, .col = 14 },

        Expect{ .string = ")", .tag = .rparen, .line = 6, .col = 1 },

        //        Expect{ .string = "+", .type = .plus },
        //        Expect{ .string = "{", .type = .lbrace },
        //        Expect{ .string = "}", .type = .rbrace },
        //        Expect{ .string = "fn", .type = .keyword_function },
        //        Expect{ .string = "let", .type = .keyword_let },
        //        Expect{ .string = "100", .type = .int },
        //        Expect{ .string = "1", .type = .int },
        //        Expect{ .string = "4.2", .type = .float },
        //        Expect{ .string = ".01", .type = .float },
        //        Expect{ .string = ".", .type = .period },
        //        Expect{ .string = "else", .type = .keyword_else },
        //        Expect{ .string = "if", .type = .keyword_if },
        //        Expect{ .string = "true", .type = .keyword_true },
        //        Expect{ .string = "return", .type = .keyword_return },
        //        Expect{ .string = "==", .type = .equal },
        //        Expect{ .string = "!=", .type = .not_equal },
        //        Expect{ .string = "print", .type = .keyword_print },
    };

    var lexer = Lexer.init(source);

    var i: usize = 0;

    while (i < expected.len) {
        const token = lexer.nextToken();
        const literal = lexer.source[token.location.offset..(token.location.offset + token.location.len)];
        try testing.expectEqualStrings(expected[i].string, literal);
        try testing.expectEqual(expected[i].tag, token.tag);
        try testing.expectEqual(expected[i].line, token.location.line);
        try testing.expectEqual(expected[i].col, token.location.column);

        i += 1;
    }

    const eof_token = lexer.nextToken();
    try testing.expectEqual(eof_token.tag, .eof);
}
