//! By convention, root.zig is the root source file when making a package.
pub const Ast = @import("Parser/Ast.zig");
pub const Repl = @import("Repl.zig");

test  {
    _ = @import("Parser/Ast.zig");
    _ = @import("Compiler.zig");
}
