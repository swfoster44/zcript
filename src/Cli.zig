const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Io = std.Io;

file_io: Io,
stderr: *Writer,
tokens: Tokens,
gpa: Allocator,
usage_strings: UsageStrings,

const Args = []const [:0]const u8;
const ArgVal = [] const u8;
const Cli = @This();
const Tokens = std.MultiArrayList(Token);

const Error = enum(u4){
    Argument,
    InvalidArgument,
    OutOfMemory,
    MissingValue,
};

const Token = struct {
    tag: Tag,
    value: []const u8,

    pub const Tag = enum {
        debug,
        file,
        value,
        none,
    };
};

const UsageStrings = std.EnumMap(Token.Tag, []const u8);

pub fn init(gpa: Allocator, io: Io, stderr: *Writer) Cli {
    
    const usage_strings = UsageStrings.init(
    .{
        .debug = "print chunks",
        .file = "file containing zcript code"

    });

    return .{
        .gpa = gpa,
        .stderr = stderr,
        .tokens = .empty,
        .file_io = io,
        .usage_strings = usage_strings,
    };
}

pub fn deinit(cli: *Cli) void {

    if (cli.tokens.len > 0) {
        cli.tokens.deinit(cli.gpa);
    }
}

fn addToken(cli: *Cli, tag: Token.Tag, arg_val: ArgVal) ?void {
    cli.tokens.append(
        cli.gpa,
        Token{.tag = tag, .value = arg_val},
    ) catch {
        return cli.errorMessage(.OutOfMemory, .{"Tokens"});
    };
}

fn printStdErr(cli: *Cli, comptime fmt: []const u8, args: anytype) ?void {
    cli.stderr.print(fmt, args) catch {
        cli.deinit();
        std.debug.panic("Cannot print to stderr", .{});
    };

    cli.stderr.flush() catch {
        cli.deinit();
        std.debug.panic("Cannot flush stderr", .{});
    };
}

fn errorMessage(cli: *Cli, err: Error, args: anytype) ?void {
    return switch (err) {
        .InvalidArgument => cli.printStdErr("invlid arg: '{s}'\n", args),
        .Argument => cli.printStdErr("arguments must begin with a '{s}'\n", args),
        .OutOfMemory => cli.printStdErr("{s} is out of memory\n", args),
        .MissingValue => cli.printStdErr("{s} requires a value\n", args),
    };
}

//expects args.len > 1 
pub fn parse(cli: *Cli, args: Args) ?void {

    var index: usize = 1;

    while (index < args.len) {

        const arg = args[index];

        if(!std.mem.startsWith(u8, arg, "-")) {
           return cli.errorMessage(Error.Argument, .{"-"});
        }

        const trimmed_arg = std.mem.trimStart(u8, arg, "-");
        const arg_type = std.meta.stringToEnum(Token.Tag,trimmed_arg);

        if (arg_type) |at | {

            var found_arg_type: Token.Tag = .none;
            var value: []const u8 = "";

            sw: switch (at) {
                .debug => |t| {
                    index += 1;
                    found_arg_type = t;
                },
                
                .file => |t| {
                    index += 1;
                    found_arg_type = t;
                    continue :sw .value; 
                },

                .value => |t| {
                    
                    // -value is not allowed
                    if (found_arg_type == .none) return cli.errorMessage(.InvalidArgument, .{@tagName(t)});

                    if (index >= args.len) {
                        return cli.errorMessage(.MissingValue, .{@tagName(found_arg_type)});
                    }

                    value = std.mem.span(args[index].ptr);

                    index += 1;
                },

                else => |t| {
                    return cli.errorMessage(.InvalidArgument, .{@tagName(t)});
                },
            }

            if (cli.addToken(found_arg_type, value) == null) {
                return null;
            }

        } else {
            return cli.errorMessage(.InvalidArgument, .{arg});
        }

        
    }
}

pub fn filePath(cli: *Cli) []const u8 {
    for (cli.tokens.items(.tag), 0..) |t, i| {
        if (t == .file) {
            return cli.tokens.items(.value)[i];
        }
    }
    return "";
}

pub fn debug(cli: *Cli) bool {
    for (cli.tokens.items(.tag)) |t| {
        if (t == .debug) {
            return true;
        }
    }

    return false;
}


