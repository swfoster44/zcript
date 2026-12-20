const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Ast = @import("Parser/Ast.zig");
const Token = @import("Parser/Token.zig");
const Ierror = @import("Ierror.zig");
const Vm = @import("Vm.zig");
const Disassembler = @import("Compiler/Disassembler.zig");

gpa: Allocator,
ast: *Ast,
ierror: ?Ierror.Object,
code: Vm.Code,
constants: Vm.Constants,
chunks: Vm.Chunks,
chunk: Vm.Chunk,

const Compiler = @This();

const Error = error{
    Compiler,
} || std.fmt.ParseIntError || std.fmt.ParseFloatError || Allocator.Error || Vm.Range.Error;

pub fn compile(gpa: Allocator, ast: *Ast) Error!Compiler {
    var compiler = Compiler{
        .gpa = gpa,
        .ast = ast,
        .ierror = null,
        .code = .empty,
        .constants = .empty,
        .chunks = .empty,
        //safety: this will be set by compiler.newChunk()
        .chunk = undefined,
    };

    compiler.newChunk();
    try compiler.evalNodes(@fromBackingInt(0));
    return compiler;
}

pub fn deinit(comp: *Compiler) void {
    comp.chunks.deinit(comp.gpa);
    comp.constants.deinit(comp.gpa);
    comp.code.deinit(comp.gpa);
}

pub fn chunkSlice(comp: *Compiler, chunk: *Vm.Chunk) Vm.ChunkSlice {
    const code_start = @backingInt(chunk.code_range.start);
    const code_cntr = @backingInt(chunk.code_range.cntr);
    const code = comp.code.items[code_start .. code_start + code_cntr];

    const constant_start = @backingInt(chunk.constants_range.start);
    const constant_cntr = @backingInt(chunk.constants_range.cntr);
    const constants = comp.constants.items[constant_start .. constant_start + constant_cntr];

    return Vm.ChunkSlice{ .code = code, .constants = constants };
}

fn newChunk(comp: *Compiler) void {
    const code_range = Vm.Range{
        .start = @fromBackingInt(comp.code.items.len),
        .cntr = @fromBackingInt(0),
    };

    const constant_range = Vm.Range{
        .start = @fromBackingInt(comp.constants.items.len),
        .cntr = @fromBackingInt(0),
    };

    comp.chunk = Vm.Chunk{
        .code_range = code_range,
        .constants_range = constant_range,
    };
}

// used to append opcodes to code
fn appendOpCode(comp: *Compiler, opc: Vm.OpCode) Error!void {
    const int: u8 = @backingInt(opc);
    try comp.code.append(comp.gpa, int);
    try comp.chunk.code_range.increase();
}

// used append constant indexes to code
fn appendCode(comp: *Compiler, item: Vm.BitSize) Error!void {
    try comp.code.append(comp.gpa, item);
    try comp.chunk.code_range.increase();
}

// appends values to constants
fn appendConstant(comp: *Compiler, value: Vm.Value) Error!Vm.Range.ByteIndex {
    try comp.constants.append(comp.gpa, value);
    const index = comp.chunk.constants_range.cntr;
    try comp.chunk.constants_range.increase();
    return index;
}

fn appendOpCodeValue(comp: *Compiler, opc: Vm.OpCode, value: Vm.Value) Error!void {
    try comp.appendOpCode(opc);
    const index = try comp.appendConstant(value);
    try comp.appendCode(@backingInt(index));
}

fn appendValue(comp: *Compiler, value: Vm.Value) Error!void {
    const index = try comp.appendConstant(value);
    try comp.appendCode(@backingInt(index));
}

fn errorObject(comp: *Compiler, node: Ast.Node.Index, err: Ierror.Object.Tag) void {
    const token = comp.ast.nodeTokenIndex(node);
    comp.ierror = Ierror.Object{ .tag = err, .token = token };
}

fn evalNodes(comp: *Compiler, node: Ast.Node.Index) Error!void {
    if (comp.ierror != null) return;

    const tag = comp.ast.nodeTag(node);

    const text = if (tag != .root) comp.ast.nodeTokenLiteral(node) else "";

    switch (tag) {
        .root => try comp.evalProgram(node),

        .int_expr => {
            const int = std.fmt.parseInt(Vm.Int, text, 10) catch {
                comp.errorObject(node, .not_integer);
                return;
            };

            try comp.appendOpCodeValue(.CONSTANT, .{ .int = int });
        },

        .let_statement => {
            const node_data = comp.ast.nodeData(node);

            const expr = node_data.node_node.@"1";
            try comp.evalNodes(expr);

            const ident = comp.ast.nodeTokenLiteral(node_data.node_node.@"0");
            try comp.appendOpCodeValue(.IDENT, .{ .string = ident });

            try comp.appendOpCode(.ASSIGN);

            //            try comp.appendOpCode(.ASSIGN);
            //
            //            const node_data = comp.ast.nodeData(node);
            //
            //            const ident = comp.ast.nodeTokenLiteral(node_data.node_node.@"0");
            //            try comp.appendOpCodeValue(.IDENT, .{ .string = ident });
            //
            //            const expr = node_data.node_node.@"1";
            //            try comp.evalNodes(expr);
        },

        .print_statement => {
            const node_data = comp.ast.nodeData(node);
            try comp.evalNodes(node_data.node);
            try comp.appendOpCode(.PRINT);
        },

        .ident_expr => {

            //TODO: Check against keywords
            const ident = comp.ast.nodeTokenLiteral(node);
            try comp.appendOpCodeValue(.IDENT, .{ .string = ident });
        },

        .bool_expr => {
            if (std.mem.eql(u8, Token.lexeme(Token.Tag.keyword_true).?, text)) {
                try comp.appendOpCode(.TRUE);
            } else if (std.mem.eql(u8, Token.lexeme(Token.Tag.keyword_false).?, text)) {
                try comp.appendOpCode(.FALSE);
            } else {
                unreachable;
            }
        },

        .null_expr => {
            if (std.mem.eql(u8, Token.lexeme(Token.Tag.keyword_nill).?, text)) {
                try comp.appendOpCode(.NILL);
            } else {
                unreachable;
            }
        },

        .prefix_expr => {
            const data = comp.ast.nodeData(node);
            try comp.evalNodes(data.node); // right

            if (std.mem.eql(u8, Token.lexeme(Token.Tag.bang).?, text)) {
                try comp.appendOpCode(.NOT);
            } else if (std.mem.eql(u8, Token.lexeme(Token.Tag.minus).?, text)) {
                try comp.appendOpCode(.NEGATE);
            } else {
                unreachable;
            }
        },

        .infix_expr => try comp.evalInfixExpr(node),

        else => comp.errorObject(node, .unknown_expression_statement),
    }
}

fn evalInfixExpr(comp: *Compiler, node: Ast.Node.Index) !void {
    const data = comp.ast.nodeData(node);
    const left = data.node_node.@"0";
    const right = data.node_node.@"1";

    switch (comp.ast.nodeTokenTag(node)) {
        .plus => try comp.appendOpCode(.ADD),
        .minus => try comp.appendOpCode(.SUBTRACT),
        .asterix => try comp.appendOpCode(.MULTIPLY),
        .slash => try comp.appendOpCode(.DIVIDE),
        .equal => try comp.appendOpCode(.EQUAL),
        .less_than => try comp.appendOpCode(.LESS),
        .greater_than => try comp.appendOpCode(.GREATER),
        else => unreachable,
    }

    try comp.evalNodes(left);
    try comp.evalNodes(right);
}

fn evalProgram(comp: *Compiler, node: Ast.Node.Index) Error!void {
    const data = comp.ast.nodeData(node);
    const list = comp.ast.extraDataSlice(data.extra_range, Ast.Node.Index);

    for (list) |index| {
        try comp.evalNodes(index);

        if (comp.ierror != null) return;

        try comp.appendOpCode(.RETURN);
        try comp.chunks.append(comp.gpa, comp.chunk);
        comp.newChunk();
    }
}

pub fn disassemble(comp: *Compiler, arena: Allocator, writer: *Io.Writer) !void {
    var dis = Disassembler.init(arena, comp);

    try writer.print("== Debug ==\n", .{});
    try writer.flush();

    for (comp.chunks.items) |chunk| {
        var ch: Vm.Chunk = chunk;
        var slice = comp.chunkSlice(&ch);
        const string = dis.disassemble(&slice);

        try writer.print("{s}", .{string});
        try writer.flush();
    }
}

// used for testing
pub fn disassemble2(comp: *Compiler, arena: Allocator) []u8 {
    var dis = Disassembler.init(arena, comp);

    var ch: Vm.Chunk = comp.chunks.items[0];
    var slice = comp.chunkSlice(&ch);
    const string = dis.disassemble(&slice);

    return string;
}

pub fn renderCompilerErrors(comp: *Compiler, stderr: *Io.Writer) !void {
    if (comp.ierror == null) return;

    var ie = Ierror{ .ast = comp.ast, .gpa = comp.gpa };

    const string = try ie.compilerErrorString(&comp.ierror.?);
    defer comp.gpa.free(string);
    errdefer comp.gpa.free(string);

    try stderr.print("{s}\n", .{string});
    try stderr.flush();
}

test {
    _ = @import("Compiler/compiler_test.zig");
    _ = @import("Compiler/Disassembler.zig");
}
