pub fn main(init: std.process.Init) !void {
    var sm: @import("Machine.zig").Simple = .{};

    var start: std.Io.Timestamp = .now(init.io, .awake);
    sm.process(.green);
    sm.process(.red);
    sm.process(.green);
    sm.process(.red);
    std.debug.print("Took {f}\n", .{start.untilNow(init.io, .awake)});

    std.debug.print("{}\n", .{sm.regions[0]});
}

const std = @import("std");
