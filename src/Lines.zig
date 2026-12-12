const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

count: Count,
cur_line: u32,
gpa: Allocator, 

const Lines = @This();
const Count = std.ArrayList(Line);

const Line = struct {
    position: usize,
    count: u32,
};

pub fn addLine(lines: *Lines, position: usize) !void {
    const line = Line{.position = position, .count = 0};
    try lines.count.append(line);
    lines.cur_line = lines.cur_line + 1;
}

fn increaseCount(lines: *Lines) !void {
    const index: usize = @intCast(lines.cur_line - 1);
    lines.count.items[index] += 1;
}

test {
    var lines = Lines{
        .count = .empty,
        .cur_line = 0,
        .gpa = testing.allocator,
    };

    lines.addLine();
}
