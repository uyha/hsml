const Machine = @This();

states: std.ArrayList(State),

pub const Parsed = struct {
    content: []const u8,
    tokens: []const Token,

    root: usize,
    eof: usize,
    nodes: []const Ast.Node,
};

pub const Error = Allocator.Error || error{ MissingRootState, MissingNode };

pub fn init(arena: Allocator, parsed: Parsed) Error!Machine {
    var states: std.ArrayList(State) = .empty;
    var walker: Walker = try .init(arena, parsed, &states);
    defer walker.deinit(arena);

    try walker.walk(arena);

    return .{ .states = states };
}

const Walker = struct {
    content: []const u8,
    tokens: []const Token,

    root: usize,
    eof: usize,
    nodes: []const Ast.Node,

    states: *std.ArrayList(State),

    iter: Ast.Iterator,

    fn init(
        gpa: Allocator,
        parsed: Parsed,
        states: *std.ArrayList(State),
    ) Allocator.Error!Walker {
        return .{
            .content = parsed.content,
            .tokens = parsed.tokens,
            .nodes = parsed.nodes,
            .root = parsed.root,
            .eof = parsed.eof,
            .states = states,
            .iter = try .init(gpa, &.{parsed.root}, parsed.nodes),
        };
    }
    fn deinit(self: *Walker, gpa: Allocator) void {
        self.iter.deinit(gpa);
    }

    // TODO: Finish walk
    fn walk(self: *Walker, gpa: Allocator) Error!void {
        _ = self.takeState(gpa) catch |e| return switch (e) {
            error.MissingNode => error.MissingRootState,
            else => e,
        };
    }

    fn discardSlice(
        self: *Walker,
        gpa: Allocator,
        expected: []const Ast.Node.Tag,
    ) Error!void {
        for (expected) |node| {
            try self.discard(gpa, node);
        }
    }
    fn discard(self: *Walker, gpa: Allocator, comptime expected: Ast.Node.Tag) Error!void {
        _ = try self.take(gpa, expected);
    }

    fn take(
        self: *Walker,
        gpa: Allocator,
        comptime expected: Ast.Node.Tag,
    ) Error!@FieldType(Ast.Node, @tagName(expected)) {
        const item = try self.iter.next(gpa) orelse return error.MissingNode;
        if (item == .end) unexpectedEnd();
        if (item.node != expected) unexpected(item.node);

        return @field(item.node, @tagName(expected));
    }

    fn takeIdentifier(self: *Walker, gpa: Allocator) Error![]const u8 {
        const content = try self.take(gpa, .identifier);
        return content.lexeme(self.content);
    }

    fn takeState(self: *Walker, gpa: Allocator) Error!usize {
        const item = try self.iter.next(gpa) orelse return error.MissingNode;

        return switch (item) {
            .node => |node| switch (node.state) {
                .bare => try self.takeStateBare(gpa),
                .import => try self.takeStateImport(gpa),
                .full => try self.takeStateFull(gpa),
            },
            .end => unexpectedEnd(),
        };
    }
    fn takeStateBare(self: *Walker, gpa: Allocator) Error!usize {
        return try self.addState(gpa, .bare(try self.takeIdentifier(gpa)));
    }
    fn takeStateImport(self: *Walker, gpa: Allocator) Error!usize {
        return try self.addState(gpa, .import(
            try self.takeIdentifier(gpa),
            try self.takeString(gpa),
        ));
    }
    fn takeStateFull(self: *Walker, gpa: Allocator) Error!usize {
        const index = try self.addState(gpa, .full(try self.takeIdentifier(gpa)));

        while (try self.iter.next(gpa)) |item| switch (item) {
            .node => |node| switch (node) {
                .events => {
                    self.states.items[index].definition.full.events = try self.takeEvents(gpa);
                },
                .states => {
                    // Getting the result and assigning it needs to be done separately since
                    // `.takeStates` can relocate `.states` which makes the assignment assigns
                    // to a stale value
                    const states = try self.takeStates(gpa);
                    self.states.items[index].definition.full.states = states;
                },
                .transitions => {
                    self.states.items[index].definition.full.transitions =
                        try self.takeTransitions(gpa);
                },
                else => unexpected(node),
            },
            .end => break,
        };

        return index;
    }

    fn addState(self: *Walker, gpa: Allocator, state: State) Allocator.Error!usize {
        try self.states.append(gpa, state);
        return self.states.items.len - 1;
    }

    fn takeStates(self: *Walker, gpa: Allocator) Error!std.ArrayList(usize) {
        var result: std.ArrayList(usize) = .empty;

        while (self.iter.peek()) |item| switch (item) {
            .node => |node| switch (node) {
                .state => try result.append(gpa, try self.takeState(gpa)),
                else => unexpected(node),
            },
            .end => break,
        };

        return result;
    }

    fn takeEvents(self: *Walker, gpa: Allocator) Error!std.ArrayList(Event) {
        var result: std.ArrayList(Event) = .empty;

        while (try self.iter.next(gpa)) |item| switch (item) {
            .node => |node| switch (node) {
                .map => |map| try result.append(gpa, try self.takeEvent(gpa, map)),
                else => unexpected(node),
            },
            .end => break,
        };

        return result;
    }
    fn takeEvent(self: *Walker, gpa: Allocator, map: Ast.Map) Error!Event {
        return switch (map) {
            .bare => .bare(
                try self.takeIdentifier(gpa),
                try self.takeString(gpa),
            ),
            .lang => .lang(
                try self.takeIdentifier(gpa),
                try self.takeLang(gpa),
            ),
        };
    }

    fn takeTransitions(
        self: *Walker,
        gpa: Allocator,
    ) Error!std.ArrayList(Transition) {
        var result: std.ArrayList(Transition) = .empty;

        try self.discard(gpa, .identifier);
        while (try self.iter.next(gpa)) |item| switch (item) {
            .node => |node| switch (node) {
                .transition => try result.append(gpa, try self.takeTransition(gpa)),
                else => unexpected(node),
            },
            .end => break,
        };

        return result;
    }
    fn takeTransition(self: *Walker, gpa: Allocator) Error!Transition {
        try self.discard(gpa, .transition);

        var start: bool = false;
        while (try self.iter.next(gpa)) |item| switch (item) {
            .node => |node| switch (node) {
                .star => start = true,
                else => unreachable,
            },
            .end => break,
        };

        return .{
            .start = start,
        };
    }

    fn takeString(self: *Walker, gpa: Allocator) Error![]const u8 {
        try self.discard(gpa, .string);
        const content = try self.take(gpa, .string_content);

        return content.lexeme(self.content);
    }

    fn takeLang(self: *Walker, gpa: Allocator) Error!Event.Lang {
        var result: Event.Lang = .empty;

        while (try self.iter.next(gpa)) |item| switch (item) {
            .node => |node| switch (node) {
                .bare => try result.put(
                    gpa,
                    try self.takeIdentifier(gpa),
                    try self.takeString(gpa),
                ),
                else => unexpected(node),
            },
            .end => break,
        };

        return result;
    }

    fn printCurrent(self: *const Walker) void {
        std.debug.print("{any}\n", .{self.iter.peek()});
    }
    fn unexpectedEnd() noreturn {
        return std.debug.panic("unexpected end", .{});
    }
    fn unexpected(node: Ast.Node) noreturn {
        return std.debug.panic("unexpected node: {}\n", .{node});
    }
};

const std = @import("std");
const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

const Token = @import("Token.zig");
const Ast = @import("Ast.zig");

const Event = @import("machine/Event.zig");
const State = @import("machine/State.zig");
const Transition = @import("machine/Transition.zig");
