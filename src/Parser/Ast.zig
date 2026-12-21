const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const builtin = @import("builtin");
const Token = @import("Token.zig");
const Lexer = @import("Lexer.zig");
const Parser = @import("Parser.zig");
const Render = @import("Ast/Render.zig");
const Ast = @This();
const Ierror = @import("../Ierror.zig");

source: []const u8,
nodes: NodeList.Slice,
extra_data: ExtraData.Slice,
errors: ErrorList.Slice,
tokens: TokenList.Slice,

pub const NodeList = std.MultiArrayList(Node);
pub const ExtraData = std.ArrayList(u32);
pub const ErrorList = std.ArrayList(Ierror.Object);
pub const TokenList = std.MultiArrayList(Token);

pub const TokenIndex = usize;

pub const ExtraIndex = enum(u32) {
    _,

    pub fn toIndex(extra: ExtraIndex) Node.Index {
        const int = @backingInt(extra);
        return @fromBackingInt(@intCast(int));
    }

    pub fn toInt(extra: ExtraIndex) u32 {
        return @backingInt(extra);
    }
};

//TODO: figure these out
//const MAX_NODES = 100;
const MAX_TOKENS = 100;

pub fn deinit(ast: *Ast, gpa: Allocator) void {
    gpa.free(ast.errors);
    gpa.free(ast.extra_data);
    ast.tokens.deinit(gpa);
    ast.nodes.deinit(gpa);

    if (!builtin.is_test) {
        gpa.free(ast.source);
    }
}

pub fn nodeData(ast: *Ast, index: Node.Index) Node.Data {
    return ast.nodes.items(.data)[@backingInt(index)];
}

pub fn nodeTag(ast: *Ast, index: Node.Index) Node.Tag {
    return ast.nodes.items(.tag)[@backingInt(index)];
}

pub fn nodeTokenLiteral(ast: *Ast, index: Node.Index) []const u8 {
    const token_index = ast.nodeTokenIndex(index);
    return ast.tokenLiteral(token_index);
}

pub fn nodeTokenIndex(ast: *Ast, index: Node.Index) Ast.TokenIndex {
    return ast.nodes.items(.main_token)[@backingInt(index)];
}

pub fn tokenLiteral(ast: *Ast, token_index: TokenIndex) []const u8 {
    const location: Token.Location = ast.tokens.items(.location)[token_index];
    return ast.source[location.offset..(location.offset + location.len)];
}

pub fn nodeTokenTag(ast: *Ast, index: Node.Index) Token.Tag {
    const token_index = ast.nodeTokenIndex(index);
    return ast.tokens.items(.tag)[token_index];
}

pub fn tokenTag(ast: *Ast, index: Ast.TokenIndex) Token.Tag {
    return ast.tokens.items(.tag)[index];
}

pub fn extraDataSlice(ast: Ast, range: Node.SubRange, comptime T: type) []const T {
    return @ptrCast(ast.extra_data[@backingInt(range.start)..@backingInt(range.end)]);
}

pub fn extraData(ast: Ast, index: ExtraIndex, comptime T: type) T {
    //const fields = std.meta.fields(T);
    const info = @typeInfo(T).@"struct";
    var result: T = undefined;
    inline for (info.field_names, info.field_types, 0..) |name, ftype, i| {
        @field(result, name) = switch (ftype) {
            Node.Index,
            ExtraIndex,
            => @fromBackingInt(@intCast(ast.extra_data[@backingInt(index) + i])),
            TokenIndex => ast.extra_data[@backingInt(index) + i],
            else => unreachable,
        };
    }
    return result;
}

pub fn parse(gpa: Allocator, source: []const u8) Parser.Error!Ast {
    var token_list = try TokenList.initCapacity(gpa, MAX_TOKENS);
    defer token_list.deinit(gpa);

    var lexer = Lexer.init(source);

    while (true) {
        const token = lexer.nextToken();
        try token_list.append(gpa, token);
        if (token.tag == .eof) break;
    }

    var tokens = token_list.toOwnedSlice();
    errdefer tokens.deinit(gpa);
    return try parseTokens(gpa, source, tokens);
}

pub fn parseTokens(
    gpa: Allocator,
    source: []const u8,
    tokens: TokenList.Slice,
) Parser.Error!Ast {
    var parser = Parser{
        .source = source,
        .gpa = gpa,
        .cur_token = 0,
        .nodes = .empty,
        .errors = .empty,
        .tokens = tokens,
        .scratch = .empty,
        .extra_data = .empty,
    };

    // TODO: set list sizes,

    defer parser.nodes.deinit(gpa);
    defer parser.errors.deinit(gpa);
    defer parser.scratch.deinit(gpa);
    defer parser.extra_data.deinit(gpa);

    errdefer parser.nodes.deinit(gpa);
    errdefer parser.errors.deinit(gpa);
    errdefer parser.scratch.deinit(gpa);

    if (!builtin.is_test) {
        errdefer gpa.free(parser.source);
    }

    try parser.parseRoot();

    return .{
        .source = source,
        .nodes = parser.nodes.toOwnedSlice(),
        .errors = try parser.errors.toOwnedSlice(gpa),
        .tokens = tokens,
        .extra_data = try parser.extra_data.toOwnedSlice(gpa),
    };
}

pub const Node = struct {
    main_token: TokenIndex,
    tag: Tag,
    data: Data,

    pub const Index = enum(u32) {
        root = 0,
        none = std.math.maxInt(u32),
        _,
    };

    pub const Tag = enum {
        root,

        let_statement,
        return_statement,
        expr_statement,
        block_statement,
        ident_expr,
        prefix_expr,
        int_expr,
        bool_expr,
        null_expr,
        infix_expr,
        if_expr,
        func_lit_expr,
        call_expr,
        print_statement,

        none,
    };

    pub const Data = union(Storage) {
        node_node: struct { Index, Index }, // let statement
        node: Index, // return statement, expression statement, prefix expression
        node_extra: struct { Index, ExtraIndex }, // if expression?????
        extra_node: struct { ExtraIndex, Index },
        extra_range: SubRange,
        none: void,

        const Storage = enum(u32) {
            node_node,
            node,
            node_extra,
            extra_node,
            extra_range,
            none,
        };
    };

    pub const SubRange = struct {
        start: ExtraIndex,
        end: ExtraIndex,
    };

    pub const If = struct {
        then_expr: Index,
        else_expr: Index,
    };
};

pub const Position = struct {
    line: usize,
    column: usize,
    begin_new_line: usize,
    end_new_line: usize,
};

// calculate position in the source file using lines and columns
pub fn position(ast: *Ast, token: TokenIndex) Position {
    var line: usize = 1;
    var begin_nl: usize = 0;
    var end_nl: usize = 0;

    const location: Token.Location = ast.tokens.items(.location)[token];
    var start: usize = 0;

    while (true) {
        if (start >= location.len) break;

        const source_slice = ast.source[start..];
        const new_line = std.mem.findScalar(u8, source_slice, '\n');

        if (new_line) |nl| {
            line += 1;
            start += nl + 1;
            begin_nl = end_nl;
            end_nl += nl;
        } else {
            break;
        }
    }

    return .{
        .line = line - 1,
        .column = (location.offset - begin_nl) + 1,
        .begin_new_line = begin_nl,
        .end_new_line = end_nl,
    };
}

pub fn renderParserErrors(ast: *Ast, gpa: Allocator, writer: *Writer) !void {
    var ie = Ierror{ .ast = ast, .gpa = gpa };

    for (ast.errors) |obj| {
        var o = obj;
        const string = try ie.parserErrorString(&o);
        defer gpa.free(string);
        try writer.print("{s}\n", .{string});
        try writer.flush();
    }
}

//caller must free returned string
pub fn render(ast: *Ast, gpa: Allocator, precedence: bool) Allocator.Error![]u8 {
    var renderer = Render{
        .ast = ast,
        .gpa = gpa,
        .list = .empty,
        .precedence = precedence,
    };

    const root = Node.Index.root;
    const root_data = ast.nodeData(root);

    const start = root_data.extra_range.start.toInt();
    const end = root_data.extra_range.end.toInt();

    // TODO: this needs to be changed
    for (ast.extra_data[start..end]) |index| {
        try renderer.statements(@fromBackingInt(@intCast(index)));
    }
    return try renderer.string();
}

test {
    _ = @import("Lexer.zig");
    _ = @import("parser_test.zig");
}
