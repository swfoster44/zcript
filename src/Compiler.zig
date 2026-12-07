const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Ast = @import("Parser/Ast.zig");
const Ierror = @import("Ierror.zig");
const Vm = @import("Vm.zig");
const Disassembler = @import("Compiler/Disassembler.zig");

gpa: Allocator,
ast: Ast,
ierror: ?Ierror.Object,
code: Vm.Code,
constants: Vm.Constants,
chunks: Vm.Chunks,
chunk: Vm.Chunk,

const Compiler = @This();

const Error = error{
    Compiler,
} || std.fmt.ParseIntError || std.fmt.ParseFloatError || Allocator.Error || Vm.Range.Error;

pub fn compile(gpa: Allocator, source: []const u8) !Compiler {
    const ast = try Ast.parse(gpa, source);

    var compiler = Compiler{
        .gpa = gpa,
        .ast = ast,
        .ierror = null,
        .code = .empty,
        .constants = .empty,
        .chunks = .empty,
    };

    compiler.newChunk();
    try compiler.evalNodes(@fromBackingInt(0));
    return compiler;
}

fn newChunk(comp: *Compiler) void {

    const code_range = Vm.Range{
        .start = @fromBackingInt(comp.code.items.len),
        .cntr = @fromBackingInt(0),
    };

    const constant_range = Vm.Range{
        .start = @fromBackingInt(comp.constants.len),
        .cntr = @fromBackingInt(0),
    };

    comp.chunk = Vm.Chunk{
        .code_range = code_range, 
        .constants_range = constant_range,
    };
}

fn appendOpCode(comp: *Compiler, opc: Vm.OpCode) Error!void {
    const int: u8 = @backingInt(opc);
    try comp.code.append(comp.gpa, int);
    try comp.chunk.code_range.increase();
}

fn appendCode(comp: *Compiler, item: Vm.BitSize) Error!void {
    try comp.code.append(comp.gpa, item);
    try comp.chunk.code_range.increase();
}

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

fn evalNodes(comp: *Compiler, node: Ast.Node.Index) Error!void {
    if (comp.ierror != null) return;

    const tag = comp.ast.nodeTag(node);
    
    const text = if (tag != .root) comp.ast.nodeTokenLiteral(node) else "";

    switch (tag) {
        .root => try comp.evalProgram(node),

        .int_expr =>  {
            const int =  std.fmt.parseInt(Vm.Int, text, 10) catch {
                comp.errorObject(node, .not_integer);
                return;
            };
            try comp.appendOpCodeValue(.INTEGER, .{ .int = int });
        },

        .let_statement => {
            try comp.appendOpCode(.ASSIGN);

            const node_data = comp.ast.nodeData(node);

            const ident = comp.ast.nodeTokenLiteral(node_data.node_node.@"0");
            try comp.appendOpCodeValue(.IDENT, .{ .string = ident });

            const expr = node_data.node_node.@"1";
            try comp.evalNodes(expr);
        },

        .ident_expr => {
            const ident = comp.ast.nodeTokenLiteral(node);
            try comp.appendOpCodeValue(.IDENT, .{ .string = ident });
        },
    }
}

fn errorObject(comp: *Compiler, node: Ast.Node.Index, err: Ierror.Object.Tag) void {
    const token = comp.ast.nodeTokenIndex(node);
    comp.ierror = Ierror.Object{.tag = err, .token = token};
}

fn evalProgram(comp: *Compiler, node: Ast.Node.Index) Error!void {

    const data = comp.ast.nodeData(node);
    const list = comp.ast.extraDataSlice(data.extra_range, Ast.Node.Index);

    for (list) |index| {
        try comp.evalNodes(index);
       
        if (comp.ierror != null) return;
        const chunk = comp.data.chunk();
        comp.chunks.appendAssumeCapacity(chunk);
    }

}

pub fn disassemble(comp: *Compiler, writer: Io.Writer) void {
    const dis = Disassembler{
        .writer = writer,
        .code = &comp.code,
        .constants = &comp.constants,
    };

    dis.disassembleChunk(&comp.chunk, "Test");
}

test {
    _ = @import("Compiler/bytecode.zig");
}
