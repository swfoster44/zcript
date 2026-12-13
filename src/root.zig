//! By convention, root.zig is the root source file when making a package.
pub const Ast = @import("Parser/Ast.zig");
pub const Repl = @import("Repl.zig");
pub const Compiler = @import("Compiler.zig");
pub const Cli = @import("Cli.zig");
pub const Vm = @import("Vm.zig");

test  {
    _ = @import("Parser/Ast.zig");
    _ = @import("Compiler.zig");
}
