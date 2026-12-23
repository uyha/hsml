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
            .bare => {
                try printIndent(writer, self.indent);
                try writer.print("{s}", .{self.state.name});
            },
            .import => |value| {
                try printIndent(writer, self.indent);
                try writer.print("{s} from {s}", .{ self.state.name, value });
            },
            .full => |value| {
                try printIndent(writer, self.indent);
                try writer.print("{s} {{\n", .{self.state.name});

                if (self.states.len > 0) {
                    try printIndent(writer, self.indent + 1);
                    try writer.print("states {{\n", .{});

                    for (value.states.items) |state| {
                        try writer.print("{f}\n", .{
                            self.states[state].formatter(self.states, self.indent + 2),
                        });
                    }

                    try printIndent(writer, self.indent + 1);
                    try writer.print("}}\n", .{});
                }

                if (value.events.items.len > 0) {
                    try printIndent(writer, self.indent + 1);
                    try writer.print("events {{\n", .{});

                    for (value.events.items) |event| {
                        for (0..self.indent + 2) |_| try writer.print("  ", .{});
                        try writer.print("{f}\n", .{event});
                    }

                    try printIndent(writer, self.indent + 1);
                    try writer.print("}}\n", .{});
                }

                try printIndent(writer, self.indent);
                try writer.print("}}\n", .{});
            },
        }
    }

    fn printIndent(writer: *std.Io.Writer, indent: usize) std.Io.Writer.Error!void {
        for (0..indent) |_| try writer.print("  ", .{});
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
