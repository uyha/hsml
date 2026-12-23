start: bool,
state: State,
event: Event,
guards: []const []const u8,
actions: []const []const u8,
to: ?[]const u8,

const Transition = @This();

pub fn deinit(self: *const Transition, gpa: std.mem.Allocator) void {
    gpa.free(self.guards);
    gpa.free(self.actions);
}

pub fn format(self: Transition, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.print("{s}({s}, {s})", .{
        if (self.start) "*" else " ",
        if (self.state == .named) self.state.named else "_",
        if (self.event == .named) self.event.named else "_",
    });

    if (self.guards.len > 0) {
        try writer.print(" when (", .{});

        for (self.guards, 0..) |guard, i| {
            if (i == 0) {
                try writer.print("{s}", .{guard});
            } else {
                try writer.print(", {s}", .{guard});
            }
        }

        try writer.print(")", .{});
    }

    if (self.actions.len > 0) {
        try writer.print(" call (", .{});

        for (self.actions, 0..) |action, i| {
            if (i == 0) {
                try writer.print("{s}", .{action});
            } else {
                try writer.print(", {s}", .{action});
            }
        }

        try writer.print(")", .{});
    }

    if (self.to) |name| {
        try writer.print(" goto {s}", .{name});
    }
}

pub const State = union(enum) {
    named: []const u8,
    any,

    pub fn name(value: []const u8) @This() {
        return .{ .named = value };
    }
};

pub const Event = union(enum) {
    named: []const u8,
    any,

    pub fn name(value: []const u8) @This() {
        return .{ .named = value };
    }
};

const std = @import("std");
