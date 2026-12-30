pub fn main(init: std.process.Init) !void {
    var sm: @import("Machine.zig").Simple = .{};

    var start: std.Io.Timestamp = .now(init.io, .awake);
    std.log.info("Regions: {any}", .{sm.regions});
    std.log.info("Processed: {}", .{sm.processReduced(.green)});
    std.log.info("Regions: {any}", .{sm.regions});
    std.log.info("Processed: {}", .{sm.processReduced(.red)});
    std.log.info("Regions: {any}", .{sm.regions});
    std.log.info("Processed: {}", .{sm.processReduced(.yellow)});
    std.log.info("Regions: {any}", .{sm.regions});
    std.log.info("Processed: {}", .{sm.processReduced(.red)});
    std.log.info("Regions: {any}", .{sm.regions});

    std.debug.print("Took {f}\n", .{start.untilNow(init.io, .awake)});
}

const std = @import("std");
