const Tree = @This();
pub const Error = std.mem.Allocator.Error;

root: usize,
eof: usize,
nodes: []const Node,

pub fn parse(
    arena: std.mem.Allocator,
    content: []const u8,
    tokens: []const Token,
) Error!Tree {
    var nodes: std.ArrayList(Node) = .empty;
    var state: Parser = .{
        .arena = arena,

        .nodes = &nodes,
        .content = content,
        .tokens = tokens,
    };
    return .{
        .root = try state.state() orelse try state.missing(.brace_open),
        .eof = try state.eof(),
        .nodes = try nodes.toOwnedSlice(arena),
    };
}

pub const Node = union(enum) {
    pub const Tag = @typeInfo(Node).@"union".tag_type.?;

    state: State,

    bind: Bind,
    decl: Decl,

    states: Many,
    resources: Many,
    events: Many,
    guards: Many,
    actions: Many,
    regions: Many,

    transitions: Many,
    transition: Transition,
    transition_from: Transition.From,
    transition_to: Transition.To,
    transition_guards: Many,
    transition_actions: Many,

    when: Token,
    goto: Token,
    brace_open: Token,
    brace_close: Token,
    colon: Token,
    comma: Token,
    identifier: Token,
    call: Token,
    paren_open: Token,
    paren_close: Token,
    star: Token,
    underscore: Token,
    from: Token,

    string: struct { open: usize, content: usize, close: usize },
    string_open: Token,
    string_content: Token,
    string_close: Token,

    unexpected: Token,
    missing: Token.Type,

    eof: Token,
};

pub const State = union(enum) {
    bare: usize,
    import: struct { name: usize, from: usize, string: usize },
    full: Many,
};
pub const Bind = struct {
    name: usize,
    string: usize,
};
pub const Decl = union(enum) {
    bare: usize,
    bind: usize,
    block: Many,
};

pub const Many = struct {
    name: usize,
    open: usize,
    close: usize,

    items: []const usize,
    seps: []const usize,
};

pub const Transition = struct {
    from: usize,
    to: ?usize,
    guard: ?usize,
    action: ?usize,

    pub const From = struct {
        open: usize,
        close: usize,

        state: usize,
        comma: usize,
        event: usize,
    };
    pub const To = struct {
        goto: usize,
        name: usize,
    };
};

const Parser = struct {
    arena: Allocator,

    nodes: *std.ArrayList(Node),
    content: []const u8,
    tokens: []const Token,

    current: usize = 0,

    fn currentToken(self: *const Parser) Token {
        assert(self.current < self.tokens.len);
        return self.tokens[self.current];
    }
    fn peek(self: *const Parser) ?Token {
        assert(self.current < self.tokens.len);
        if (self.current + 1 < self.tokens.len) {
            return self.tokens[self.current + 1];
        }
        return null;
    }
    fn lexeme(self: *const Parser, source: Token) []const u8 {
        assert(self.current < self.tokens.len);
        return source.lexeme(self.content);
    }
    fn append(self: *Parser, value: Node) Error!usize {
        try self.nodes.append(self.arena, value);
        return self.nodes.items.len - 1;
    }
    fn unexpected(self: *Parser) Error!usize {
        defer self.current += 1;
        return try self.append(.{ .unexpected = self.currentToken() });
    }
    fn missing(self: *Parser, expected: Token.Type) Error!usize {
        return try self.append(.{ .missing = expected });
    }
    fn named(self: *Parser, comptime expected: []const u8) Error!?usize {
        const current = self.currentToken();
        if (current.type == .eof) {
            return try self.append(@unionInit(Node, "missing", .identifier));
        }
        if (current.type != .identifier or
            !std.mem.eql(u8, expected, self.lexeme(current)))
        {
            return null;
        }

        self.current += 1;
        return try self.append(.{ .identifier = current });
    }
    fn token(self: *Parser, comptime expected: Token.Type) Error!?usize {
        const current = self.currentToken();
        if (current.type == .eof) {
            return try self.append(@unionInit(Node, "missing", expected));
        }
        if (current.type != expected) {
            return null;
        }

        self.current += 1;
        return try self.append(@unionInit(Node, @tagName(expected), current));
    }
    fn tokenTrailing(self: *Parser, comptime expected: Token.Type) Error!?usize {
        const current = self.currentToken();
        if (current.type != expected) {
            return null;
        }

        self.current += 1;
        return try self.append(@unionInit(Node, @tagName(expected), current));
    }
    fn tokenOrMissing(self: *Parser, comptime expected: Token.Type) Error!usize {
        if (try self.token(expected)) |index| {
            return index;
        }
        return try self.missing(expected);
    }
    fn identifier(self: *Parser) Error!?usize {
        return try self.token(.identifier);
    }
    fn string(self: *Parser) Error!?usize {
        return try self.append(.{ .string = .{
            .open = try self.token(.string_open) orelse return null,
            .content = try self.token(.string_content) orelse unreachable,
            .close = try self.tokenOrMissing(.string_close),
        } });
    }

    fn eof(self: *Parser) Error!usize {
        const current = self.currentToken();
        if (current.type == .eof) {
            return try self.append(.{ .eof = current });
        }

        self.current += 1;
        return try self.missing(.eof);
    }

    fn state(self: *Parser) Error!?usize {
        const name = try self.identifier() orelse return null;
        const current = self.currentToken();

        switch (current.type) {
            .from => {
                return try self.append(.{ .state = .{ .import = .{
                    .name = name,
                    .from = try self.token(.from) orelse unreachable,
                    .string = try self.string() orelse try self.missing(.string_open),
                } } });
            },
            .brace_open => {
                const result = try self.many(
                    .{ .open = .brace_open, .close = .brace_close, .seperator = .comma },
                    component,
                );
                return try self.append(.{ .state = .{ .full = result.of(name) } });
            },
            else => return try self.append(.{ .state = .{ .bare = name } }),
        }
    }
    fn component(self: *Parser) Error!?usize {
        const matches = &.{
            .{ .tag = .resources, .child = decl },
            .{ .tag = .states, .child = state },
            .{ .tag = .events, .child = decl },
            .{ .tag = .guards, .child = decl },
            .{ .tag = .actions, .child = decl },
            .{ .tag = .regions, .child = identifier },
            .{ .tag = .transitions, .child = transition },
        };
        const config: ManyConfig = .{
            .open = .brace_open,
            .close = .brace_close,
            .seperator = .comma,
        };
        inline for (matches) |match| {
            if (try self.named(@tagName(match.tag))) |name| {
                const result = try self.many(config, match.child);

                return try self.append(@unionInit(
                    Node,
                    @tagName(match.tag),
                    result.of(name),
                ));
            }
        }

        return try self.unexpected();
    }
    const ManyConfig = struct {
        open: Token.Type,
        close: Token.Type,
        seperator: Token.Type,
    };
    const ManyResult = struct {
        open: usize,
        close: usize,
        items: []const usize,
        seps: []const usize,

        fn of(self: ManyResult, name: usize) Many {
            return .{
                .name = name,
                .open = self.open,
                .close = self.close,

                .items = self.items,
                .seps = self.seps,
            };
        }
    };
    fn many(
        self: *Parser,
        comptime config: ManyConfig,
        comptime child: fn (self: *Parser) Error!?usize,
    ) Error!ManyResult {
        const open = try self.tokenOrMissing(config.open);

        var items: std.ArrayList(usize) = .empty;
        var seps: std.ArrayList(usize) = .empty;

        const close = blk: {
            if (try self.token(config.close)) |index| {
                break :blk index;
            }
            while (true) {
                if (items.items.len != seps.items.len) {
                    assert(items.items.len == seps.items.len + 1);
                    try seps.append(self.arena, try self.missing(.comma));
                }
                if (try child(self)) |item| {
                    try items.append(self.arena, item);
                } else {
                    break :blk try self.unexpected();
                }
                if (try self.tokenTrailing(config.seperator)) |comma| {
                    try seps.append(self.arena, comma);
                }

                if (try self.token(config.close)) |index| {
                    break :blk index;
                }
            }
        };
        return .{
            .open = open,
            .close = close,
            .items = try items.toOwnedSlice(self.arena),
            .seps = try seps.toOwnedSlice(self.arena),
        };
    }

    fn transition(self: *Parser) Error!?usize {
        return try self.append(.{ .transition = .{
            .from = try self.transitionFrom() orelse try self.missing(.paren_open),
            .guard = try self.transitionGuard(),
            .action = try self.transitionAction(),
            .to = try self.transitionTo(),
        } });
    }
    fn transitionFrom(self: *Parser) Error!?usize {
        return try self.append(.{ .transition_from = .{
            .open = try self.token(.paren_open) orelse return try self.unexpected(),
            .state = try self.token(.identifier) orelse try self.tokenOrMissing(.underscore),
            .comma = try self.tokenOrMissing(.comma),
            .event = try self.token(.identifier) orelse try self.tokenOrMissing(.underscore),
            .close = try self.tokenOrMissing(.paren_close),
        } });
    }
    fn transitionGuard(self: *Parser) Error!?usize {
        const name = try self.token(.when) orelse return null;
        const content = try self.many(
            .{ .open = .paren_open, .close = .paren_close, .seperator = .comma },
            identifier,
        );
        return try self.append(.{ .transition_guards = content.of(name) });
    }
    fn transitionAction(self: *Parser) Error!?usize {
        const name = try self.token(.call) orelse return null;
        const content = try self.many(
            .{ .open = .paren_open, .close = .paren_close, .seperator = .comma },
            identifier,
        );
        return try self.append(.{ .transition_actions = content.of(name) });
    }
    fn transitionTo(self: *Parser) Error!?usize {
        return try self.append(.{ .transition_to = .{
            .goto = try self.token(.goto) orelse return null,
            .name = try self.tokenOrMissing(.identifier),
        } });
    }

    fn decl(self: *Parser) Error!?usize {
        if (try self.bare()) |index| {
            return try self.append(.{ .decl = .{ .bare = index } });
        }
        if (try self.bind()) |index| {
            return try self.append(.{ .decl = .{ .bind = index } });
        }

        const name = try self.identifier() orelse return null;
        const result = try self.many(
            .{ .open = .brace_open, .close = .brace_close, .seperator = .comma },
            bind,
        );
        return try self.append(.{ .decl = .{ .block = result.of(name) } });
    }
    fn bare(self: *Parser) Error!?usize {
        const current = self.currentToken();
        if (current.type != .identifier) return null;

        if (self.peek()) |next| {
            if (next.type == .comma or next.type == .brace_close) {
                return try self.identifier();
            }
            return null;
        } else {
            return try self.identifier();
        }
    }
    fn bind(self: *Parser) Error!?usize {
        const current = self.currentToken();
        const next = self.peek() orelse return null;

        if (current.type != .identifier or next.type != .string_open) {
            return null;
        }

        return try self.append(.{ .bind = .{
            .name = try self.identifier() orelse unreachable,
            .string = try self.string() orelse unreachable,
        } });
    }
};

const Formatter = struct {
    tree: *const Tree,
    content: []const u8,

    pub fn format(self: Formatter, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (self.tree.nodes) |node| {
            switch (node) {
                .brace_close,
                .brace_open,
                .call,
                .colon,
                .comma,
                .from,
                .goto,
                .identifier,
                .paren_close,
                .paren_open,
                .star,
                .underscore,
                .string_open,
                .string_content,
                .string_close,
                .when,
                => |token| try writer.print("'{s}'", .{token.lexeme(self.content)}),
                inline .transitions,
                .transition,
                .transition_actions,
                .transition_guards,
                .transition_from,
                .transition_to,
                .string,
                .bind,
                .decl,
                .events,
                .actions,
                .guards,
                .state,
                .states,
                => |_, tag| try writer.print("<{s}>", .{@tagName(tag)}),
                .missing => |value| try writer.print("missing \"{f}\"", .{value}),
                else => try writer.print("{}", .{node}),
            }

            try writer.print("\n", .{});
        }
    }
};
pub fn formatter(self: *const Tree, content: []const u8) Formatter {
    return .{ .tree = self, .content = content };
}

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const assert = std.debug.assert;
const t = std.testing;

const Scanner = @import("Scanner.zig");
const Token = @import("Token.zig");
