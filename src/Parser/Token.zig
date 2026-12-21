const Token = @This();

tag: Tag,
location: Location,

pub const Location = struct {
    offset: usize,
    line: usize,
    len: usize,
    column: usize,
};

pub const Tag = enum(u32) {
    illegal,
    eof,

    ident,
    int,
    float,

    // operators
    assign,
    plus,
    minus,
    bang,
    asterix,
    slash,
    equal,
    not_equal,
    less_than,
    greater_than,

    comma,
    semicolon,
    period,

    lparen,
    rparen,
    lbrace,
    rbrace,

    keyword_function,
    keyword_let,
    keyword_true,
    keyword_false,
    keyword_if,
    keyword_else,
    keyword_return,
    keyword_nill,
    keyword_print,
};

pub fn lexeme(tag: Tag) ?[]const u8 {
    return switch (tag) {
        .illegal,
        .eof,
        .ident,
        .int,
        .float,
        => null,

        .assign => "=",
        .plus => "+",
        .minus => "-",
        .bang => "!",
        .asterix => "*",
        .slash => "/",
        .equal => "==",
        .not_equal => "!=",
        .less_than => "<",
        .greater_than => ">",

        .comma => ",",
        .semicolon => ";",
        .period => ".",

        .lparen => "(",
        .rparen => ")",
        .lbrace => "{",
        .rbrace => "}",

        .keyword_function => "fn",
        .keyword_let => "let",
        .keyword_true => "true",
        .keyword_false => "false",
        .keyword_if => "if",
        .keyword_else => "else",
        .keyword_return => "return",
        .keyword_nill => "nill",
        .keyword_print => "print",
    };
}
