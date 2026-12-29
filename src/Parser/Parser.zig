const std = @import("std");
const Allocator = std.mem.Allocator;
const Ast = @import("Ast.zig");
const Token = @import("Token.zig");
const Ierror = @import("../Ierror.zig");
const Parser = @This();

gpa: Allocator,
nodes: Ast.NodeList,
tokens: Ast.TokenList.Slice,
cur_token: Ast.TokenIndex,
scratch: std.ArrayList(Ast.Node.Index), // stores indexes before being transfered to extra_data
extra_data: Ast.ExtraData, // an array list of u32
errors: Ast.ErrorList,
source: []const u8,

pub const Error = error{ParserError} || Allocator.Error;

pub fn addNode(
    parser: *Parser,
    tag: Ast.Node.Tag,
) Error!Ast.Node.Index {
    const i = parser.nodes.len;

    const node = Ast.Node{
        .main_token = parser.cur_token,
        .tag = tag,
        .data = .{ .none = {} },
    };

    try parser.nodes.append(parser.gpa, node);

    return @fromBackingInt(@intCast(i));
}

pub fn addExpressionStatement(parser: *Parser, node: Ast.Node.Index) Error!Ast.Node.Index {
    const i = parser.nodes.len;

    const main_token: usize = parser.nodes.items(.main_token)[@backingInt(node)];

    const expr_stmt = Ast.Node{
        .main_token = main_token,
        .tag = .expr_statement,
        .data = .{ .node = node },
    };

    try parser.nodes.append(parser.gpa, expr_stmt);

    return @fromBackingInt(@intCast(i));
}

pub fn assertToken(parser: *Parser, token_type: Token.Tag) bool {
    return @backingInt(token_type) == @backingInt(parser.currentTokenTag());
}

pub fn tokenType(parser: *Parser, token_index: Ast.TokenIndex) Token.Tag {
    return parser.tokens.items(.type)[token_index][token_index];
}

pub fn currentTokenTag(parser: *Parser) Token.Tag {
    return parser.tokens.items(.tag)[parser.cur_token];
}

pub fn peekTokenTag(parser: *Parser) Token.Tag {
    return parser.tokens.items(.tag)[parser.cur_token + 1];
}

pub fn expectedToken(parser: *Parser, token_tag: Token.Tag) bool {
    return token_tag == parser.tokens.items(.tag)[parser.cur_token + 1];
}

pub fn nextToken(parser: *Parser) void {
    parser.cur_token += 1;
}

pub fn eatToken(parser: *Parser) void {
    parser.nextToken();
    parser.nextToken();
}

pub fn addData(parser: *Parser, index: Ast.Node.Index, data: Ast.Node.Data) void {
    parser.nodes.items(.data)[@backingInt(index)] = data;
}

pub fn peekTokenError(parser: *Parser, err_tag: Ierror.Object.Tag) Error!void {
    try parser.errors.append(
        parser.gpa,
        .{ .tag = err_tag, .token = parser.cur_token + 1 },
    );
}

pub fn currentTokenError(parser: *Parser, err_tag: Ierror.Object.Tag) Error!void {
    try parser.errors.append(
        parser.gpa,
        .{ .tag = err_tag, .token = parser.cur_token },
    );
}

// from std.zig.Ast
// stores struct fields into an array
fn addExtra(parser: *Parser, extra: anytype) Error!Ast.ExtraIndex {
    const info = @typeInfo(@TypeOf(extra)).@"struct";
    try parser.extra_data.ensureUnusedCapacity(parser.gpa, info.field_names.len);
    const result: Ast.ExtraIndex = @fromBackingInt(@intCast(parser.extra_data.items.len));
    inline for (info.field_names, info.field_types) |name, ftype| {
        const data: u32 = switch (ftype) {
            Ast.Node.Index,
            Ast.ExtraIndex,
            => @backingInt(@field(extra, name)),
            else => Error.ParserError,
        };
        parser.extra_data.appendAssumeCapacity(data);
    }
    return result;
}

fn listToSpan(p: *Parser, list: []const Ast.Node.Index) Error!Ast.Node.SubRange {
    try p.extra_data.appendSlice(p.gpa, @ptrCast(list));
    return .{
        .start = @fromBackingInt(@intCast(p.extra_data.items.len - list.len)),
        .end = @fromBackingInt(@intCast(p.extra_data.items.len)),
    };
}

pub fn parseRoot(parser: *Parser) !void {

    // temporary storage for node indexes
    const scratch_top = parser.scratch.items.len;
    defer parser.scratch.shrinkRetainingCapacity(scratch_top);

    // safety: main_token remains undefined
    // data will be set at the end of this function
    const root = Ast.Node{
        .main_token = undefined,
        .tag = .root,
        .data = undefined,
    };

    // root is index 0
    try parser.nodes.append(parser.gpa, root);

    // these are top level statements. root is their parent
    while (true) {
        if (parser.currentTokenTag() == .eof) break;

        const node_index = try parser.parseStatement();

        if (node_index) |index| {
            try parser.scratch.append(parser.gpa, index);
        }

        parser.nextToken();
    }

    // slice of Ast.Node.Index indexes that correspond to top level statements
    const items = parser.scratch.items[scratch_top..];

    const sub_range = try parser.listToSpan(items);
    const data = Ast.Node.Data{ .extra_range = sub_range };
    parser.addData(.root, data);
}

pub fn parseAssignStatement(parser: *Parser) Error!?Ast.Node.Index {
    if (parser.peekTokenTag() != .assign) {
        return parser.parseExpression(.lowest);
    }

    const assignment_var = try parser.addNode(.ident_expr);
    parser.nextToken();

    // =
    const stmt = try parser.addNode(.assign_statement);
    parser.nextToken();

    // = expr
    const expr = try parser.parseExpression(.lowest);
    if (expr == null) {
        try parser.currentTokenError(.ExpectedExpression);
        return null;
    }

    if (!parser.expectedToken(.semicolon)) {
        try parser.peekTokenError(.ExpectedSemicolon);
        return null;
    }

    const data = Ast.Node.Data{ .node_node = .{ assignment_var, expr.? } };
    parser.addData(stmt, data);

    return stmt;
}

pub fn parseLetStatement(parser: *Parser) Error!?Ast.Node.Index {
    if (!parser.assertToken(.keyword_let)) {
        try parser.currentTokenError(.ExpectedLetKeyword);
        return null;
    }

    const stmt = try parser.addNode(.let_statement);

    if (!parser.expectedToken(.ident)) {
        try parser.peekTokenError(.ExpectedIdentifier);
        return null;
    }

    parser.nextToken(); // identifier

    const ident = try parser.addNode(.ident_expr);

    if (!parser.expectedToken(.assign)) {
        try parser.peekTokenError(.ExpectedAssign);
        return null;
    }

    parser.nextToken(); // assign token
    parser.nextToken();

    const expr = try parser.parseExpression(.lowest);
    if (expr == null) {
        try parser.currentTokenError(.ExpectedExpression);
        return null;
    }

    if (!parser.expectedToken(.semicolon)) {
        try parser.peekTokenError(.ExpectedSemicolon);
        return null;
    }

    parser.nextToken();

    const data = Ast.Node.Data{ .node_node = .{ ident, expr.? } };
    parser.addData(stmt, data);

    return stmt;
}

pub fn parseReturnStatement(parser: *Parser) Error!?Ast.Node.Index {
    if (!parser.assertToken(.keyword_return)) {
        try parser.currentTokenError(.ExpectedReturnKeyword);
        return null;
    }

    const stmt = try parser.addNode(.return_statement);

    parser.nextToken();

    const expr = try parser.parseExpression(.lowest);
    if (expr == null) {
        try parser.currentTokenError(.ExpectedExpression);
        return null;
    }

    if (!parser.expectedToken(.semicolon)) {
        try parser.peekTokenError(.ExpectedSemicolon);
        return null;
    }

    parser.nextToken(); // discard semicolon

    const data = Ast.Node.Data{ .node = expr.? };
    parser.addData(stmt, data);

    return stmt;
}

pub fn parsePrintStatement(parser: *Parser) Error!?Ast.Node.Index {
    if (!parser.assertToken(.keyword_print)) {
        try parser.currentTokenError(.ExpectedPrint);
        return null;
    }

    const stmt = try parser.addNode(.print_statement);

    parser.nextToken();

    const expr = try parser.parseExpression(.lowest);
    if (expr == null) {
        try parser.currentTokenError(.ExpectedExpression);
        return null;
    }

    if (!parser.expectedToken(.semicolon)) {
        try parser.peekTokenError(.ExpectedSemicolon);
        return null;
    }

    parser.nextToken(); // discard semicolon

    const data = Ast.Node.Data{ .node = expr.? };
    parser.addData(stmt, data);

    return stmt;
}

pub fn parseStatement(parser: *Parser) Error!?Ast.Node.Index {
    switch (parser.currentTokenTag()) {
        .keyword_let => return try parser.parseLetStatement(),
        .keyword_return => return try parser.parseReturnStatement(),
        .keyword_print => return try parser.parsePrintStatement(),
        .ident => return try parser.parseAssignStatement(),
        else => return parser.parseExpressionStatement(),
    }
}

pub const Precedence = enum {
    lowest,
    equals,
    less_greater,
    sum,
    product,
    prefix,
    call,
};

const Precedences = std.enums.directEnumArrayDefault(
    Token.Tag,
    Precedence,
    Precedence.lowest,
    0,
    .{
        .equal = Precedence.equals,
        .not_equal = Precedence.equals,

        .less_than = Precedence.less_greater,
        .greater_than = Precedence.less_greater,
        .plus = Precedence.sum,
        .minus = Precedence.sum,
        .slash = Precedence.product,
        .asterix = Precedence.product,
        .lparen = Precedence.call,
    },
);

fn peekPrecedence(parser: *Parser) Precedence {
    const t = parser.peekTokenTag();
    return Precedences[@backingInt(t)];
}

fn currentPrecedence(parser: *Parser) Precedence {
    const t = parser.currentTokenTag();
    return Precedences[@backingInt(t)];
}

pub fn parseExpressionStatement(parser: *Parser) Error!?Ast.Node.Index {
    const expr = try parser.parseExpression(.lowest);
    if (expr == null) return null;

    //TODO: error if no semicolon

    if (parser.peekTokenTag() == .semicolon) {
        parser.nextToken();
    }

    const node = try parser.addExpressionStatement(expr.?);

    return node;
}

fn parseExpression(parser: *Parser, precedence: Precedence) Error!?Ast.Node.Index {
    var prefix = try parser.parsePrefixExpression();

    if (prefix == null) {
        return null;
    }

    // while the precedence on the left is less than the right
    while (!(parser.peekTokenTag() == .semicolon) and
        (@backingInt(precedence) < @backingInt(parser.peekPrecedence())))
    {
        // in the loop, prefix becomes lhs of the expr

        parser.nextToken();
        const infix = try parser.parseInfixExpression(prefix.?);

        if (infix == null) {
            return null;
        }

        prefix = infix;
    }

    return prefix;
}

fn parsePrefixExpression(parser: *Parser) Error!?Ast.Node.Index {
    return switch (parser.currentTokenTag()) {
        .bang,
        .minus,
        => blk: {
            const expr1 = try parser.addNode(.prefix_expr);
            parser.nextToken();

            const expr2 = try parser.parseExpression(.prefix);
            if (expr2 == null) {
                try parser.currentTokenError(.ExpectedExpression);
                return null;
            }

            parser.nodes.items(.data)[@backingInt(expr1)] = Ast.Node.Data{ .node = expr2.? };

            break :blk expr1;
        },
        else => parser.parsePrimaryExpression(),
    };
}

fn parseInfixExpression(parser: *Parser, left_index: Ast.Node.Index) Error!?Ast.Node.Index {
    switch (parser.currentTokenTag()) {
        .plus,
        .minus,
        .slash,
        .asterix,
        .equal,
        .not_equal,
        .less_than,
        .greater_than,
        => {

            // infix operator
            const expr = try parser.addNode(.infix_expr);
            const precedence = parser.currentPrecedence();

            parser.nextToken(); // token to the right of the operator

            const right_index = try parser.parseExpression(precedence);
            if (right_index == null) return null;

            parser.addData(
                expr,
                Ast.Node.Data{ .node_node = .{ left_index, right_index.? } },
            );

            return expr;
        },

        .lparen => return parser.parseCallExpression(left_index),

        else => {
            try parser.currentTokenError(.ExpectedInfix);
            return null;
        },
    }
}

fn parsePrimaryExpression(parser: *Parser) Error!?Ast.Node.Index {
    return switch (parser.currentTokenTag()) {
        .int => try parser.addNode(.int_expr),
        .ident => try parser.addNode(.ident_expr),

        .keyword_true,
        .keyword_false,
        => try parser.addNode(.bool_expr),

        .keyword_nill => try parser.addNode(.null_expr),
        .lparen => try parser.parseGroupedExpression(),
        .keyword_if => try parser.parseIfExpression(),
        .keyword_function => try parser.parseFunctionLiteral(),

        else => null,
    };
}

fn parseGroupedExpression(parser: *Parser) Error!?Ast.Node.Index {
    parser.nextToken(); //token after lparen
    const expr = try parser.parseExpression(.lowest);

    if (expr == null) {
        try parser.currentTokenError(.ExpectedExpression);
        return null;
    }

    if (!parser.expectedToken(.rparen)) {
        try parser.peekTokenError(.ExpectedRparen);
        return null;
    }

    parser.nextToken();

    return expr.?;
}

fn parseBlockStatement(parser: *Parser) Error!Ast.Node.Index {
    const scratch_top = parser.scratch.items.len;
    defer parser.scratch.shrinkRetainingCapacity(scratch_top);

    const block = try parser.addNode(.block_statement);

    parser.nextToken();

    while (true) {
        if (parser.currentTokenTag() == .eof or parser.currentTokenTag() == .rbrace) break;

        const node_index = try parser.parseStatement();

        if (node_index) |index| {
            try parser.scratch.append(parser.gpa, index);
        }

        parser.nextToken();
    }

    const items = parser.scratch.items[scratch_top..];

    const sub_range = try parser.listToSpan(items);

    parser.addData(
        block,
        .{ .extra_range = sub_range },
    );

    return block;
}

fn parseIfExpression(parser: *Parser) Error!?Ast.Node.Index {

    //if
    const if_expr = try parser.addNode(.if_expr);

    //(
    if (!parser.expectedToken(.lparen)) {
        try parser.peekTokenError(.ExpectedLparen);
        return null;
    }

    parser.nextToken();

    //condition
    const condition = try parser.parseExpression(.lowest);
    if (condition == null) {
        //try parser.currentTokenError(.expected_expression);
        return null;
    }

    if (!parser.expectedToken(.lbrace)) {
        try parser.currentTokenError(.ExpectedLbrace);
        return null;
    }

    parser.nextToken(); // skip left brace

    // index to block
    const then_expr = try parser.parseBlockStatement();

    if (parser.currentTokenTag() != .rbrace) {
        try parser.currentTokenError(.ExpectedRbrace);
        return null;
    }

    //safety: this gets assigned in the below if statement
    var if_extra: Ast.Node.If = undefined;

    if (parser.peekTokenTag() == .keyword_else) {
        parser.nextToken(); // else
        const else_expr = try parser.parseBlockStatement();
        if_extra = Ast.Node.If{ .then_expr = then_expr, .else_expr = else_expr };
    } else {
        if_extra = Ast.Node.If{ .then_expr = then_expr, .else_expr = .none };
    }

    const if_extra_index = try parser.addExtra(if_extra);

    parser.addData(
        if_expr,
        .{ .node_extra = .{ condition.?, if_extra_index } },
    );

    return if_expr;
}

fn parseFunctionLiteral(parser: *Parser) Error!?Ast.Node.Index {
    const scratch_top = parser.scratch.items.len;
    defer parser.scratch.shrinkRetainingCapacity(scratch_top);

    const lit_expr = try parser.addNode(.func_lit_expr);

    if (!parser.expectedToken(.lparen)) {
        try parser.peekTokenError(.ExpectedLparen);
        return null;
    }

    parser.nextToken(); // lparen

    parser.nextToken(); // set current token to a parameter

    // parse parameters
    while (parser.currentTokenTag() != .rparen) {
        if (parser.currentTokenTag() == .comma) parser.nextToken();

        const index = try parser.parseExpressionStatement();
        if (index == null) {
            try parser.currentTokenError(.ExpectedExpression);
            return null;
        }

        try parser.scratch.append(parser.gpa, index.?);

        parser.nextToken();
    }

    const items = parser.scratch.items[scratch_top..];
    const sub_range = try parser.listToSpan(items);
    const func_params = try parser.addExtra(sub_range);

    if (!parser.expectedToken(.lbrace)) {
        try parser.currentTokenError(.ExpectedLbrace);
        return null;
    }

    parser.nextToken(); // skip left brace

    // index to block
    const func_body = try parser.parseBlockStatement();

    if (parser.currentTokenTag() != .rbrace) {
        try parser.currentTokenError(.ExpectedRbrace);
        return null;
    }

    parser.addData(
        lit_expr,
        Ast.Node.Data{ .extra_node = .{ func_params, func_body } },
    );

    return lit_expr;
}

// index is the identifier
// current token is lparen
fn parseCallExpression(parser: *Parser, left_index: Ast.Node.Index) Error!?Ast.Node.Index {
    const scratch_top = parser.scratch.items.len;
    defer parser.scratch.shrinkRetainingCapacity(scratch_top);

    const expr = try parser.addNode(.call_expr); // the token is

    parser.nextToken();

    while (parser.currentTokenTag() != .rparen) {
        const arg = try parser.parseExpression(.lowest);

        if (arg == null) {
            try parser.currentTokenError(.ExpectedExpression);
            return null;
        }

        try parser.scratch.append(parser.gpa, arg.?);

        parser.nextToken();

        if (parser.currentTokenTag() == .comma) {
            parser.nextToken();
        }
    }

    const items = parser.scratch.items[scratch_top..];
    const sub_range = try parser.listToSpan(items);
    const extra_index = try parser.addExtra(sub_range);

    parser.addData(
        expr,
        .{ .node_extra = .{ left_index, extra_index } },
    );

    return expr;
}
