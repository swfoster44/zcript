const std = @import("std");
const Allocator = std.mem.Allocator;
const builtin = @import("builtin");
const Ast = @import("../Ast.zig");

ast: *Ast,
gpa: Allocator,
list: std.ArrayList(u8),
precedence: bool,

const Render = @This();

pub fn append(render: *Render, str: []const u8) Allocator.Error!void {
    try render.list.appendSlice(render.gpa, str);
}

pub fn appendChar(render: *Render, char: u8) Allocator.Error!void {
    try render.list.append(render.gpa, char);
}

// caller owns memory
pub fn string(render: *Render) Allocator.Error![]u8 {
    return try render.list.toOwnedSlice(render.gpa);
}

pub fn statements(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    switch (render.ast.nodeTag(index)) {
        .let_statement => try render.letStatement(index),
        .return_statement => try render.returnStatement(index),
        .print_statement => try render.printStatement(index),
        .assign_statement => try render.assignStatement(index),
        .expr_statement => {
            const data = render.ast.nodeData(index);
            try render.expressions(data.node);
        },
        else => {
            try render.expressions(index);
        },
    }
}

fn block(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    const block_data = render.ast.nodeData(index);
    const extra_slice = render.ast.extraDataSlice(
        block_data.extra_range,
        Ast.Node.Index,
    );

    for (extra_slice) |i| {
        try render.statements(i);
    }
}

pub fn expressions(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    switch (render.ast.nodeTag(index)) {
        .prefix_expr => {
            if (render.precedence) try render.append("(");
            try render.append(render.ast.nodeTokenLiteral(index));
            const data = render.ast.nodeData(index);
            try render.statements(data.node);
            if (render.precedence) try render.append(")");
        },

        .null_expr,
        .ident_expr,
        .int_expr,
        .bool_expr,
        => try render.append(render.ast.nodeTokenLiteral(index)),

        .if_expr => {
            try render.append("if (");
            const data = render.ast.nodeData(index);

            //condition
            try render.statements(data.node_extra.@"0");
            try render.append(") {");

            // if struct
            const if_extra = render.ast.extraData(data.node_extra.@"1", Ast.Node.If);

            try render.block(if_extra.then_expr);
            try render.append("}");

            if (if_extra.else_expr != .none) {
                try render.append(" else {");
                try render.block(if_extra.else_expr);
                try render.append("}");
            }
        },

        .func_lit_expr => try render.functionLiteral(index),

        .call_expr => try render.callExpression(index),

        else => {
            try render.infix(index);
        },
    }
}

pub fn callExpression(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    const lparen_data = render.ast.nodeData(index);

    // function name
    const identifier = render.ast.nodeTokenLiteral(lparen_data.node_extra.@"0");
    try render.append(identifier);
    try render.append("(");

    const sub_range = render.ast.extraData(lparen_data.node_extra.@"1", Ast.Node.SubRange);

    const args = render.ast.extraDataSlice(
        sub_range,
        Ast.Node.Index,
    );

    if (args.len > 0) {
        var cntr: usize = 0;

        for (args) |arg| {
            try render.statements(arg);

            cntr += 1;

            if (cntr != args.len) {
                try render.append(", ");
            }
        }
    }

    try render.append(")");
}

pub fn functionLiteral(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    try render.append("fn(");
    const fn_data = render.ast.nodeData(index);

    const params = render.ast.extraData(fn_data.extra_node.@"0", Ast.Node.SubRange);
    const params_slice = render.ast.extraDataSlice(params, Ast.Node.Index);

    if (params_slice.len != 0) {
        // parameters
        if (params_slice.len == 1) {
            // do this here instead of having multiple function calls
            try render.append(render.ast.nodeTokenLiteral(params_slice[0]));
        } else {
            var cntr: usize = 0;

            for (params_slice) |param_index| {
                try render.append(render.ast.nodeTokenLiteral(param_index));
                cntr += 1;
                if (cntr != params_slice.len) {
                    try render.append(", ");
                }
            }
        }
    }

    try render.append(") {");

    const block_data = render.ast.nodeData(fn_data.extra_node.@"1");
    const extra_slice = render.ast.extraDataSlice(
        block_data.extra_range,
        Ast.Node.Index,
    );

    for (extra_slice) |i| {
        try render.statements(i);
    }

    try render.append("}");
}

pub fn infix(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    if (render.precedence) try render.append("(");

    const infix_data = render.ast.nodeData(index);
    const operator = render.ast.nodeTokenLiteral(index);

    try render.statements(infix_data.node_node.@"0");
    try render.append(" ");
    try render.append(operator);
    try render.append(" ");
    try render.statements(infix_data.node_node.@"1");

    if (render.precedence) try render.append(")");
}

pub fn letStatement(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    const keyword = render.ast.nodeTokenLiteral(index);
    try render.append(keyword);

    try render.appendChar(' ');

    const data: Ast.Node.Data = render.ast.nodeData(index);
    const ident_index: Ast.Node.Index = data.node_node.@"0";
    try render.expressions(ident_index);

    try render.append(" = ");

    try render.statements(data.node_node.@"1");

    try render.append(";");
    if (!builtin.is_test) try render.append("\n");
}

pub fn returnStatement(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    const keyword = render.ast.nodeTokenLiteral(index);
    try render.append(keyword);

    try render.appendChar(' ');

    const data: Ast.Node.Data = render.ast.nodeData(index);
    try render.statements(data.node);

    try render.append(";");

    if (!builtin.is_test) try render.append("\n");
}

pub fn printStatement(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    const keyword = render.ast.nodeTokenLiteral(index);
    try render.append(keyword);

    try render.appendChar(' ');

    const data: Ast.Node.Data = render.ast.nodeData(index);
    try render.expressions(data.node);

    try render.append(";");
    if (!builtin.is_test) try render.append("\n");
}

pub fn assignStatement(render: *Render, index: Ast.Node.Index) Allocator.Error!void {
    const assign = render.ast.nodeTokenLiteral(index);

    const data = render.ast.nodeData(index);

    const ident = render.ast.nodeTokenLiteral(data.node_node.@"0");
    try render.append(ident);

    try render.appendChar(' ');

    try render.append(assign);

    try render.appendChar(' ');

    try render.expressions(data.node_node.@"1");

    try render.append(";");
    if (!builtin.is_test) try render.append("\n");
}
