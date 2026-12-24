const Machine = @This();

states: []const State,

pub const Parsed = struct {
    content: []const u8,
    tokens: []const Token,

    root: usize,
    eof: usize,
    nodes: []const Tree.Node,
};

pub const Error = Allocator.Error || error{ MissingRootState, MissingNode };

pub fn init(arena: Allocator, parsed: Parsed) Error!Machine {
    var walker: Walker = try .init(parsed);
    defer walker.deinit(arena);

    try walker.walk(arena);

    return .{ .states = try walker.states.toOwnedSlice(arena) };
}

const Walker = struct {
    // Fields of the parsed structure
    content: []const u8,
    tokens: []const Token,

    root: usize,
    eof: usize,
    nodes: []const Tree.Node,

    states: std.ArrayList(State),

    fn init(
        parsed: Parsed,
    ) Allocator.Error!Walker {
        return .{
            .content = parsed.content,
            .tokens = parsed.tokens,
            .nodes = parsed.nodes,
            .root = parsed.root,
            .eof = parsed.eof,
            .states = .empty,
        };
    }
    fn deinit(self: *Walker, gpa: Allocator) void {
        self.states.deinit(gpa);
    }

    fn walk(self: *Walker, gpa: Allocator) Error!void {
        _ = self.getState(gpa, self.root) catch |e| return switch (e) {
            error.MissingNode => error.MissingRootState,
            else => e,
        };
    }

    fn at(
        self: *const Walker,
        index: usize,
        comptime tag: Tree.Node.Tag,
    ) Error!@FieldType(Tree.Node, @tagName(tag)) {
        const node = self.nodes[index];
        if (node != tag) unexpected(node);

        return @field(node, @tagName(tag));
    }
    fn maybeAt(
        self: *const Walker,
        index: ?usize,
        comptime tag: Tree.Node.Tag,
    ) Error!?@FieldType(Tree.Node, @tagName(tag)) {
        return try self.at(index orelse return null, tag);
    }

    fn getIdentifier(self: *const Walker, index: usize) Error![]const u8 {
        const content: Token = try self.at(index, .identifier);
        return content.lexeme(self.content);
    }
    fn getString(self: *const Walker, index: usize) Error![]const u8 {
        const string = try self.at(index, .string);
        const content: Token = try self.at(string.content, .string_content);
        return content.lexeme(self.content);
    }

    fn addState(self: *Walker, gpa: Allocator, state: State) Allocator.Error!usize {
        try self.states.append(gpa, state);
        return self.states.items.len - 1;
    }
    fn getState(self: *Walker, gpa: Allocator, index: usize) Error!usize {
        const node: Tree.State = try self.at(index, .state);

        return switch (node) {
            .bare => |identifier| try self.addState(gpa, .bare(
                try self.getIdentifier(identifier),
            )),
            .import => |import| try self.addState(gpa, .import(
                try self.getIdentifier(import.name),
                try self.getString(import.string),
            )),
            .full => |full| try self.getStateFull(gpa, full),
        };
    }
    fn getStateFull(self: *Walker, gpa: Allocator, full: Tree.Many) Error!usize {
        const index = try self.addState(gpa, .full(
            try self.getIdentifier(full.name),
        ));

        for (full.items.items) |item| switch (self.nodes[item]) {
            .events => |events| {
                const result = try self.getEvents(gpa, events);
                const state = &self.states.items[index].body.full;

                state.events = result;
            },
            .states => |states| {
                // Getting the result and assigning it needs to be done separately since
                // `.getStates` can relocate `.states` which makes the assignment assigns
                // to a stale value
                const result = try self.getStates(gpa, states);
                const state = &self.states.items[index].body.full;

                state.states = result;
            },
            .transitions => |transitions| {
                const result = try self.getTransitions(gpa, transitions);
                const state = &self.states.items[index].body.full;

                state.transitions = result;
            },
            .actions => {},
            else => |node| unexpected(node),
        };

        return index;
    }
    fn getStates(self: *Walker, gpa: Allocator, states: Tree.Many) Error!std.ArrayList(usize) {
        var result: std.ArrayList(usize) = .empty;

        for (states.items.items) |item| switch (self.nodes[item]) {
            .state => try result.append(gpa, try self.getState(gpa, item)),
            else => |node| unexpected(node),
        };

        return result;
    }

    fn getEvents(self: *const Walker, gpa: Allocator, events: Tree.Many) Error!std.ArrayList(Event) {
        var result: std.ArrayList(Event) = .empty;

        for (events.items.items) |event| switch (self.nodes[event]) {
            .map => |map| try result.append(gpa, try self.getEvent(gpa, map)),
            else => |node| unexpected(node),
        };

        return result;
    }
    fn getEvent(self: *const Walker, gpa: Allocator, map: Tree.Map) Error!Event {
        return switch (map) {
            .bare => |bare| self.getEventBare(bare),
            .lang => |lang| self.getEventLang(gpa, lang),
        };
    }
    fn getEventBare(self: *const Walker, index: usize) Error!Event {
        const bare: Tree.Bare = try self.at(index, .bare);
        return .bare(
            try self.getIdentifier(bare.name),
            try self.getString(bare.string),
        );
    }
    fn getEventLang(self: *const Walker, gpa: Allocator, lang: Tree.Many) Error!Event {
        var language: Event.Language = .empty;

        for (lang.items.items) |item| switch (self.nodes[item]) {
            .bare => |bare| try language.put(
                gpa,
                try self.getIdentifier(bare.name),
                try self.getString(bare.string),
            ),
            else => |node| unexpected(node),
        };

        return .language(try self.getIdentifier(lang.name), language);
    }

    fn getTransitions(
        self: *Walker,
        gpa: Allocator,
        transitions: Tree.Many,
    ) Error!std.ArrayList(Transition) {
        var result: std.ArrayList(Transition) = .empty;

        for (transitions.items.items) |item| switch (self.nodes[item]) {
            .transition => |transition| try result.append(
                gpa,
                try self.getTransition(gpa, transition),
            ),
            else => |node| unexpected(node),
        };

        return result;
    }
    fn getTransition(
        self: *const Walker,
        gpa: Allocator,
        transition: Tree.Transition,
    ) Error!Transition {
        const start = transition.star != null;
        const from: Tree.Transition.From = try self.at(transition.from, .transition_from);
        const to: ?Tree.Transition.To = try self.maybeAt(transition.to, .transition_to);
        const guards: ?Tree.Many = try self.maybeAt(transition.guard, .transition_guards);
        const actions: ?Tree.Many = try self.maybeAt(transition.action, .transition_actions);

        return .{
            .start = start,
            .from = switch (self.nodes[from.state]) {
                .identifier => .name(try self.getIdentifier(from.state)),
                .underscore => .any,
                else => |node| unexpected(node),
            },
            .event = switch (self.nodes[from.event]) {
                .identifier => .name(try self.getIdentifier(from.event)),
                .underscore => .any,
                else => |node| unexpected(node),
            },
            .guards = blk: {
                var items: std.ArrayList([]const u8) = .empty;

                if (guards) |many| {
                    for (many.items.items) |index| {
                        try items.append(gpa, try self.getIdentifier(index));
                    }
                }

                break :blk try items.toOwnedSlice(gpa);
            },
            .actions = blk: {
                var items: std.ArrayList([]const u8) = .empty;

                if (actions) |many| {
                    for (many.items.items) |index| {
                        try items.append(gpa, try self.getIdentifier(index));
                    }
                }

                break :blk try items.toOwnedSlice(gpa);
            },
            .to = if (to) |payload| try self.getIdentifier(payload.name) else null,
        };
    }

    fn printCurrent(self: *const Walker) void {
        std.debug.print("{any}\n", .{self.iter.peek()});
    }
    fn unexpectedEnd() noreturn {
        return std.debug.panic("unexpected end", .{});
    }
    fn unexpected(node: Tree.Node) noreturn {
        return std.debug.panic("unexpected node: {}\n", .{node});
    }
};

pub const Action = struct {};
pub const Event = struct {
    name: []const u8,
    body: Body,

    pub const Body = union(enum) { bare: []const u8, language: Language };
    pub const Language = std.StringArrayHashMapUnmanaged([]const u8);

    pub fn bare(name: []const u8, content: []const u8) Event {
        return .{ .name = name, .body = .{ .bare = content } };
    }
    pub fn language(name: []const u8, body: Language) Event {
        return .{ .name = name, .body = .{ .language = body } };
    }

    pub fn format(self: *const Event, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (self.body) {
            .bare => |value| try writer.print("{s} [[{s}]]", .{ self.name, value }),
            .language => |value| {
                var iter = value.iterator();

                try writer.print("{s}:", .{self.name});
                while (iter.next()) |item| {
                    try writer.print("\n    {s} [[{s}]]", .{
                        item.key_ptr.*,
                        item.value_ptr.*,
                    });
                }
            },
        }
    }
};
pub const State = struct {
    name: []const u8,
    body: Body,

    pub fn bare(name: []const u8) State {
        return .{ .name = name, .body = .bare };
    }
    pub fn import(name: []const u8, source: []const u8) State {
        return .{ .name = name, .body = .{ .import = source } };
    }
    pub fn full(name: []const u8) State {
        return .{
            .name = name,
            .body = .{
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
            switch (self.state.body) {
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

                    if (value.transitions.items.len > 0) {
                        try printIndent(writer, self.indent + 1);
                        try writer.print("transitions {{\n", .{});

                        for (value.transitions.items) |event| {
                            for (0..self.indent + 2) |_| try writer.print("  ", .{});
                            try writer.print("{f}\n", .{event});
                        }

                        try printIndent(writer, self.indent + 1);
                        try writer.print("}}\n", .{});
                    }

                    try printIndent(writer, self.indent);
                    try writer.print("}}", .{});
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
    pub const Body = union(enum) {
        bare: void,
        import: []const u8,
        full: Full,
    };
};
pub const Transition = struct {
    start: bool,
    from: Transition.State,
    event: Transition.Event,
    guards: []const []const u8,
    actions: []const []const u8,
    to: ?[]const u8,

    pub fn deinit(self: *const Transition, gpa: std.mem.Allocator) void {
        gpa.free(self.guards);
        gpa.free(self.actions);
    }

    pub fn format(self: Transition, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s}({s}, {s})", .{
            if (self.start) "*" else " ",
            if (self.from == .named) self.from.named else "_",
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
};

const std = @import("std");
const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

const Token = @import("Token.zig");
const Tree = @import("Tree.zig");
