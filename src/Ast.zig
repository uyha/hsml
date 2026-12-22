const Ast = @This();
pub const Error = std.mem.Allocator.Error;

root: usize,
eof: usize,
nodes: std.ArrayList(Node),

pub fn iterator(self: *const Ast, gpa: Allocator) Allocator.Error!Iterator {
    return try .init(gpa, &.{ self.eof, self.root }, self.nodes.items);
}

pub fn parse(
    arena: std.mem.Allocator,
    content: []const u8,
    tokens: []const Token,
) Error!Ast {
    var ast: Ast = .{ .root = undefined, .eof = undefined, .nodes = .empty };
    var state: Parser = .{
        .arena = arena,

        .nodes = &ast.nodes,
        .content = content,
        .tokens = tokens,
    };
    ast.root = try state.state() orelse try state.missing(.brace_open);
    ast.eof = try state.eof();
    return ast;
}

pub const Node = union(enum) {
    pub const Tag = @typeInfo(Node).@"union".tag_type.?;

    state: State,

    bare: Bare,
    map: Map,

    states: Many,

    resources: Many,
    events: Many,
    guards: Many,
    actions: Many,

    transitions: Many,
    transition: Transition,
    transition_from: Transition.From,
    transition_to: Transition.To,
    transition_guard: Many,
    transition_action: Many,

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

    string: struct {
        open: usize,
        content: usize,
        close: usize,
    },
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
pub const Bare = struct {
    name: usize,
    string: usize,
};
pub const Map = union(enum) {
    bare: usize,
    lang: Many,
};

pub const Many = struct {
    name: usize,
    open: usize,
    close: usize,

    items: std.ArrayList(usize) = .empty,
    seps: std.ArrayList(usize) = .empty,
};

pub const Transition = struct {
    star: ?usize,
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
            .{ .tag = .resources, .child = map },
            .{ .tag = .states, .child = state },
            .{ .tag = .events, .child = map },
            .{ .tag = .guards, .child = map },
            .{ .tag = .actions, .child = map },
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
        items: std.ArrayList(usize),
        seps: std.ArrayList(usize),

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
            .items = items,
            .seps = seps,
        };
    }

    fn transition(self: *Parser) Error!?usize {
        return try self.append(.{ .transition = .{
            .star = try self.token(.star),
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
        return try self.append(.{ .transition_guard = content.of(name) });
    }
    fn transitionAction(self: *Parser) Error!?usize {
        const name = try self.token(.call) orelse return null;
        const content = try self.many(
            .{ .open = .paren_open, .close = .paren_close, .seperator = .comma },
            identifier,
        );
        return try self.append(.{ .transition_guard = content.of(name) });
    }
    fn transitionTo(self: *Parser) Error!?usize {
        return try self.append(.{ .transition_to = .{
            .goto = try self.token(.goto) orelse return null,
            .name = try self.tokenOrMissing(.identifier),
        } });
    }
    fn bare(self: *Parser) Error!?usize {
        const current = self.currentToken();
        const next = self.peek() orelse return null;

        if (current.type != .identifier or next.type != .string_open) {
            return null;
        }

        return try self.append(.{ .bare = .{
            .name = try self.identifier() orelse unreachable,
            .string = try self.string() orelse unreachable,
        } });
    }
    fn map(self: *Parser) Error!?usize {
        if (try self.bare()) |index| {
            return try self.append(.{ .map = .{ .bare = index } });
        }

        const name = try self.identifier() orelse return null;
        const result = try self.many(
            .{ .open = .brace_open, .close = .brace_close, .seperator = .comma },
            bare,
        );
        return try self.append(.{ .map = .{ .lang = result.of(name) } });
    }
};

pub const Iterator = struct {
    stack: std.ArrayList(Index) = .empty,
    nodes: []const Node,

    pub const Index = union(enum) {
        index: usize,
        end,

        fn at(value: usize) Index {
            return .{ .index = value };
        }
    };
    pub const Item = union(enum) { node: Node, end };

    pub fn init(
        gpa: Allocator,
        initial: []const usize,
        nodes: []const Node,
    ) Allocator.Error!Iterator {
        var result: Iterator = .{ .nodes = nodes };

        for (initial) |item| {
            try result.stack.append(gpa, .at(item));
        }

        return result;
    }
    pub fn deinit(self: *Iterator, gpa: Allocator) void {
        self.stack.deinit(gpa);
    }

    pub fn peek(self: *const Iterator) ?Item {
        if (self.stack.getLastOrNull()) |index| {
            return switch (index) {
                .index => |value| .{ .node = self.nodes[value] },
                .end => .end,
            };
        }
        return null;
    }
    pub fn pop(self: *Iterator) ?Item {
        if (self.peek()) |item| {
            _ = self.stack.pop();
            return item;
        }
        return null;
    }

    pub fn next(self: *Iterator, gpa: Allocator) Allocator.Error!?Item {
        const item = self.pop() orelse return null;
        const node = switch (item) {
            .node => |node| node,
            .end => return .end,
        };

        // Do not remove the braces while iterating, they mark the beginning (not so
        // important) and the end (very important) of a many item structure.
        node: switch (node) {
            .bare => |payload| {
                try self.stack.append(gpa, .at(payload.string));
                try self.stack.append(gpa, .at(payload.name));
            },
            .map => |payload| {
                switch (payload) {
                    .bare => |bare| continue :node self.nodes[bare],
                    .lang => |lang| {
                        try self.stack.append(gpa, .end);
                        try self.appendNodes(gpa, lang.items.items);
                        try self.stack.append(gpa, .at(lang.name));
                    },
                }
            },
            .state => |payload| switch (payload) {
                .bare => |bare| try self.stack.append(gpa, .at(bare)),
                .import => |import| {
                    try self.stack.append(gpa, .at(import.string));
                    try self.stack.append(gpa, .at(import.name));
                },
                .full => |full| {
                    try self.stack.append(gpa, .end);
                    try self.appendNodes(gpa, full.items.items);
                    try self.stack.append(gpa, .at(full.name));
                },
            },
            .transition => |payload| {
                try self.stack.append(gpa, .end);
                if (payload.to) |index| {
                    try self.stack.append(gpa, .at(index));
                }
                if (payload.action) |index| {
                    try self.stack.append(gpa, .at(index));
                }
                if (payload.guard) |index| {
                    try self.stack.append(gpa, .at(index));
                }
                try self.stack.append(gpa, .at(payload.from));
                if (payload.star) |index| {
                    try self.stack.append(gpa, .at(index));
                }
            },
            .transition_from => |payload| {
                try self.stack.append(gpa, .at(payload.event));
                try self.stack.append(gpa, .at(payload.state));
            },
            .transition_to => |payload| {
                try self.stack.append(gpa, .at(payload.name));
            },
            .string => |payload| {
                try self.stack.append(gpa, .at(payload.content));
            },
            .states, .events => |payload| {
                try self.stack.append(gpa, .end);
                try self.appendNodes(gpa, payload.items.items);
            },
            inline else => |payload, tag| switch (@TypeOf(payload)) {
                Token, Token.Type => {},
                Many => {
                    try self.stack.append(gpa, .end);
                    try self.appendNodes(gpa, payload.items.items);
                    try self.stack.append(gpa, .at(payload.name));
                },
                else => @compileError(
                    std.fmt.comptimePrint("{} is not handled", .{tag}),
                ),
            },
        }

        return .{ .node = node };
    }

    fn appendNodes(self: *Iterator, gpa: Allocator, items: []const usize) Allocator.Error!void {
        var bound = items.len;
        while (bound > 0) : (bound -= 1) {
            const i = bound - 1;
            try self.stack.append(gpa, .at(items[i]));
        }
    }
};

test {
    var allocator: ArenaAllocator = .init(t.allocator);
    defer allocator.deinit();

    const arena = allocator.allocator();

    var reader: std.Io.Reader = .fixed(
        \\simple {
        \\  resources {
        \\    motor [[*Motor]],
        \\    road {
        \\      zig [[*const Road]],
        \\      cpp [[Road const &]],
        \\    }
        \\  },
        \\
        \\  events {
        \\    red [[Red]],
        \\    yellow [[Yellow]],
        \\    green [[Green]],
        \\    speed {
        \\      zig [[Speed]],
        \\      cpp [[Speed]]
        \\    }
        \\  },
        \\
        \\  guards {
        \\    has_pedestrian [[self.road.has_pedestrian()]],
        \\    has_fuel {
        \\      zig [[has_fuel(self.motor)]],
        \\      cpp [[nope()]],
        \\    }
        \\  },
        \\
        \\  actions {
        \\    harsh_stop [[self.motor.harsh_stop()]],
        \\    soft_stop [[self.motor.soft_stop()]],
        \\    accelerate {
        \\      zig [[self.motor.accelerate()]],
        \\      cpp [[this->motor.accelerate()]],
        \\    },
        \\  },
        \\
        \\  states {
        \\    running,
        \\    pausing,
        \\    accelerating,
        \\  },
        \\
        \\  transitions {
        \\   *(pausing, green) when (has_pedestrian)
        \\                     call (accelerate)
        \\                     goto accelerating,
        \\
        \\    (running, red) call (harsh_stop) goto pausing,
        \\    (running, yellow) call (soft_stop) goto pausing,
        \\    (running, green) when (has_pedestrian) call (harsh_stop) goto pausing,
        \\
        \\    (_, speed) when (stable_speed) goto running,
        \\  },
        \\}
    );
    var scanner: Scanner = try .scan(arena, &reader);
    defer scanner.deinit(arena);

    const ast: Ast = try .parse(
        arena,
        scanner.content.items,
        scanner.tokens.items,
    );

    const tokens = blk: {
        var iter = try ast.iterator(arena);
        var tokens: std.ArrayList(Token) = .empty;
        while (try iter.next(arena)) |node| {
            switch (node) {
                inline else => |payload| {
                    if (@TypeOf(payload) == Token) {
                        try tokens.append(arena, payload);
                    }
                },
            }
        }
        break :blk tokens;
    };

    try t.expectEqualSlices(Token, scanner.tokens.items, tokens.items);
}

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const assert = std.debug.assert;
const t = std.testing;

const Scanner = @import("Scanner.zig");
const Token = @import("Token.zig");
