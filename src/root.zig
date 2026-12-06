//! By convention, root.zig is the root source file when making a package.
pub const Ast = @import("Parser/Ast.zig");


test  {
    _ = @import("Parser/Ast.zig");
    _ = @import("Compiler.zig");
}
