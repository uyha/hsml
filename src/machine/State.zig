const State = @This();

name: []const u8,
definition: Definition,

pub fn bare(name: []const u8) State {
    return .{ .name = name, .definition = .bare };
}
pub fn import(name: []const u8, source: []const u8) State {
    return .{ .name = name, .definition = .{ .import = source } };
}
pub fn full(name: []const u8) State {
    return .{
        .name = name,
        .definition = .{
            .full = .{
                .states = .empty,
                .events = .empty,
                .guards = .empty,
                .actions = .empty,
                .transitions = .empty,
            },
        },
    };
}

pub fn formatter(self: *const State, states: []const State, indent: usize) Formatter {
    return .{
        .state = self,
        .states = states,
        .indent = indent,
    };
}

const Formatter = struct {
    state: *const State,
    states: []const State,
    indent: usize,

    pub fn format(self: Formatter, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (self.state.definition) {
            .bare => try writer.print("bare: {s}", .{
                self.state.name,
            }),
            .import => |value| try writer.print("import: {s} from {s}", .{
                self.state.name,
                value,
            }),
            .full => |value| {
                try writer.print("full: {s}\n", .{self.state.name});

                for (0..self.indent) |_| {
                    try writer.print("    ", .{});
                }
                try writer.print("states:\n", .{});

                for (value.states.items) |state| {
                    for (0..self.indent) |_| {
                        try writer.print("      ", .{});
                    }
                    try writer.print("{f}\n", .{self.states[state].formatter(self.states, self.indent + 1)});
                }

                for (0..self.indent) |_| {
                    try writer.print("    ", .{});
                }
                try writer.print("events:\n", .{});

                for (value.events.items) |event| {
                    for (0..self.indent) |_| {
                        try writer.print("      ", .{});
                    }
                    try writer.print("{f}\n", .{event});
                }
            },
        }
    }
};

pub const Full = struct {
    states: std.ArrayList(usize),
    events: std.ArrayList(Event),
    guards: std.ArrayList(void),
    actions: std.ArrayList(void),
    transitions: std.ArrayList(Transition),
};
pub const Definition = union(enum) {
    bare: void,
    import: []const u8,
    full: Full,
};

const std = @import("std");

const Event = @import("Event.zig");
const Transition = @import("Transition.zig");
