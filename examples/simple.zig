pub fn main() !void {
    var sm: @import("Machine.zig") = .{};

    sm.process(.green);
    sm.process(.speed);
}

const std = @import("std");
