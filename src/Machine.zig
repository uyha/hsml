const Machine = @This();

root: usize,
states: []const State,

pub const Parsed = struct {
    content: []const u8,
    tokens: []const Token,

    root: usize,
    eof: usize,
    nodes: []const Tree.Node,
};

pub const Error = Allocator.Error || error{ MissingRootState, MissingNode };

pub fn walk(arena: Allocator, parsed: Parsed) Error!Machine {
    var walker: Walker = try .init(parsed);
    defer walker.deinit(arena);

    const root = try walker.walk(arena);

    return .{
        .root = root,
        .states = try walker.states.toOwnedSlice(arena),
    };
}

const Walker = struct {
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

    fn walk(self: *Walker, gpa: Allocator) Error!usize {
        return self.getState(gpa, self.root) catch |e| return switch (e) {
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
        var states: std.ArrayList(usize) = .empty;
        var transitions: std.ArrayList(Transition) = .empty;
        var events: std.ArrayList(Event) = .empty;
        var actions: std.ArrayList(Action) = .empty;
        var guards: std.ArrayList(Guard) = .empty;
        var regions: std.ArrayList([]const u8) = .empty;

        for (full.items) |item| switch (self.nodes[item]) {
            .events => |many| events = try self.getDecls(gpa, Event, many),
            .states => |many| states = try self.getStates(gpa, many),
            .transitions => |many| transitions = try self.getTransitions(gpa, many),
            .actions => |many| actions = try self.getDecls(gpa, Action, many),
            .guards => |many| guards = try self.getDecls(gpa, Guard, many),
            .regions => |many| regions = try self.getRegions(gpa, many),
            else => |node| unexpected(node),
        };

        return try self.addState(gpa, .full(
            try self.getIdentifier(full.name),
            .{
                .states = try states.toOwnedSlice(gpa),
                .events = try events.toOwnedSlice(gpa),
                .transitions = try transitions.toOwnedSlice(gpa),
                .guards = try guards.toOwnedSlice(gpa),
                .actions = try actions.toOwnedSlice(gpa),
                .regions = try regions.toOwnedSlice(gpa),
            },
        ));
    }
    fn getStates(
        self: *Walker,
        gpa: Allocator,
        states: Tree.Many,
    ) Error!std.ArrayList(usize) {
        var result: std.ArrayList(usize) = .empty;

        for (states.items) |item| switch (self.nodes[item]) {
            .state => try result.append(gpa, try self.getState(gpa, item)),
            else => |node| unexpected(node),
        };

        return result;
    }

    fn getRegions(
        self: *Walker,
        gpa: Allocator,
        regions: Tree.Many,
    ) Error!std.ArrayList([]const u8) {
        var result: std.ArrayList([]const u8) = .empty;
        for (regions.items) |region| switch (self.nodes[region]) {
            .identifier => try result.append(gpa, try self.getIdentifier(region)),
            else => |node| unexpected(node),
        };

        return result;
    }

    fn getDecls(
        self: *const Walker,
        gpa: Allocator,
        T: type,
        events: Tree.Many,
    ) Error!std.ArrayList(T) {
        var result: std.ArrayList(T) = .empty;

        for (events.items) |event| switch (self.nodes[event]) {
            .decl => |decl| try result.append(gpa, try self.getDecl(gpa, T, decl)),
            else => |node| unexpected(node),
        };

        return result;
    }
    fn getDecl(self: *const Walker, gpa: Allocator, T: type, decl: Tree.Decl) Error!T {
        return switch (decl) {
            .bare => |bare| self.getDeclBare(T, bare),
            .bind => |bind| self.getDeclBind(T, bind),
            .block => |lang| self.getDeclBlock(gpa, T, lang),
        };
    }
    fn getDeclBare(self: *const Walker, T: type, index: usize) Error!T {
        return .{ .name = try self.getIdentifier(index), .body = .bare };
    }
    fn getDeclBind(self: *const Walker, T: type, index: usize) Error!T {
        const bind: Tree.Bind = try self.at(index, .bind);
        return .bind(
            try self.getIdentifier(bind.name),
            try self.getString(bind.string),
        );
    }
    fn getDeclBlock(
        self: *const Walker,
        gpa: Allocator,
        T: type,
        lang: Tree.Many,
    ) Error!T {
        var language: Event.Language = .empty;

        for (lang.items) |item| switch (self.nodes[item]) {
            .bind => |bind| try language.put(
                gpa,
                try self.getIdentifier(bind.name),
                try self.getString(bind.string),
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

        for (transitions.items) |item| switch (self.nodes[item]) {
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
        const from: Tree.Transition.From = try self.at(transition.from, .transition_from);
        const to: ?Tree.Transition.To = try self.maybeAt(transition.to, .transition_to);
        const guards: ?Tree.Many = try self.maybeAt(transition.guard, .transition_guards);
        const actions: ?Tree.Many = try self.maybeAt(transition.action, .transition_actions);

        return .{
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
                    for (many.items) |index| {
                        try items.append(gpa, try self.getIdentifier(index));
                    }
                }

                break :blk try items.toOwnedSlice(gpa);
            },
            .actions = blk: {
                var items: std.ArrayList([]const u8) = .empty;

                if (actions) |many| {
                    for (many.items) |index| {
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

fn Declaration(tag: anytype) type {
    return struct {
        name: []const u8,
        body: Body,

        comptime {
            _ = tag;
        }

        pub const Self = @This();
        pub const Body = union(enum) { bare, bind: []const u8, language: Language };
        pub const Language = std.StringArrayHashMapUnmanaged([]const u8);

        pub fn bind(name: []const u8, body: []const u8) Self {
            return .{ .name = name, .body = .{ .bind = body } };
        }
        pub fn language(name: []const u8, body: Language) Self {
            return .{ .name = name, .body = .{ .language = body } };
        }

        pub fn format(self: *const Self, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            switch (self.body) {
                .bare => try writer.print("{s}", .{self.name}),
                .bind => |value| try writer.print("{s} [[{s}]]", .{ self.name, value }),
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
}

pub const Action = Declaration("action");
pub const Guard = Declaration("guard");
pub const Event = Declaration("event");

pub const State = struct {
    name: []const u8,
    body: Body,

    pub const Full = struct {
        states: []const usize,
        events: []const Event,
        guards: []const Guard,
        actions: []const Action,
        transitions: []const Transition,
        regions: []const []const u8,
    };
    pub const Body = union(enum) {
        bare: void,
        import: []const u8,
        full: Full,
    };

    pub fn bare(name: []const u8) State {
        return .{ .name = name, .body = .bare };
    }
    pub fn import(name: []const u8, body: []const u8) State {
        return .{ .name = name, .body = .{ .import = body } };
    }
    pub fn full(name: []const u8, body: Full) State {
        return .{ .name = name, .body = .{ .full = body } };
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

                        for (value.states) |state| {
                            try writer.print("{f}\n", .{
                                self.states[state].formatter(self.states, self.indent + 2),
                            });
                        }

                        try printIndent(writer, self.indent + 1);
                        try writer.print("}}\n", .{});
                    }

                    inline for (.{ "events", "guards", "actions" }) |decls| {
                        if (@field(value, decls).len > 0) {
                            try printIndent(writer, self.indent + 1);
                            try writer.print("{s} {{\n", .{decls});

                            for (@field(value, decls)) |decl| {
                                for (0..self.indent + 2) |_| try writer.print("  ", .{});
                                try writer.print("{f}\n", .{decl});
                            }

                            try printIndent(writer, self.indent + 1);
                            try writer.print("}}\n", .{});
                        }
                    }

                    if (value.transitions.len > 0) {
                        try printIndent(writer, self.indent + 1);
                        try writer.print("transitions {{\n", .{});

                        for (value.transitions) |event| {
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
};

pub const Transition = struct {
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
        try writer.print("({s}, {s})", .{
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
