const std = @import("std");
const Allocator = std.mem.Allocator;
const bytecode = @import("Compiler/bytecode.zig");
const Ast = @import("Parser/Ast.zig");
const Ierror = @import("Ierror.zig");

gpa: Allocator,
ast: *Ast,
ierror: ?Ierror.Object,
data: Data,
chunks: Chunks,

const Compiler = @This();
pub const Data = bytecode.DataBlocks(1024, 1024);
const Chunks = std.MultiArrayList(bytecode.Chunk);

const Error = error{
    Compiler,
} || std.fmt.ParseIntError || std.fmt.ParseFloatError || Allocator.Error;

pub fn deinit(comp: *Compiler) void {
    comp.chunks.deinit(comp.gpa);
    comp.data.deinit(comp.gpa);
}

pub fn compile(gpa: Allocator, ast: *Ast, chunks_size: usize) !Compiler {
    const chunks = try Chunks.initCapacity(gpa, chunks_size);

    var compiler = Compiler{
        .gpa = gpa,
        .data = try Data.init(gpa),
        .chunks = chunks,
        .ast = ast,
        .ierror = null,
    };

    try compiler.eval();

    if (compiler.ierror) {}

    return compiler;
}

pub fn eval(comp: *Compiler) Error!void {
    try comp.evalNodes(@fromBackingInt(0));
}

fn evalNodes(comp: *Compiler, node: Ast.Node.Index) Error!void {
    if (comp.ierror != null) return;

    const tag = comp.ast.nodeTag(node);
    
    const text = if (tag != .root) comp.ast.nodeTokenLiteral(node) else "";

    switch (tag) {
        .root => try comp.evalProgram(node),

        .int_expr =>  {
            const int =  std.fmt.parseInt(bytecode.Int, text, 10) catch {
                comp.errorObject(node, .not_integer);
                return;
            };

            try comp.data.appendConstant(.{ .int = int });
        },

//        .let_statement => {
//            const node_data = comp.ast.nodeData(node);
//
//            const ident = comp.ast.nodeTokenLiteral(node_data.node_node.@"0");
//            comp.data.appendOpCode(.IDENT);
//            
//            comp.data.appendOpCode(.BEGIN_EXPR);
//
//            const expr = node_data.node_node.@"1";
//            try comp.evalNodes(expr);
//            comp.data.appendOpCode(.END_EXPR);
//        },
//
        .ident_expr => {
            const ident = comp.ast.nodeTokenLiteral(node);
            comp.data.setIdent(ident);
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

test {
    _ = @import("Compiler/bytecode.zig");
}
