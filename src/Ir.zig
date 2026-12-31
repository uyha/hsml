name: []const u8,
regions: []const []const u8,
states: []const []const u8,
events: []const []const u8,
nodes: []const Node,

const Ir = @This();

pub fn analyze(
    gpa: Allocator,
    root: usize,
    states: []const Machine.State,
) Allocator.Error!Ir {
    var analyzer: Analyzer = .{
        .root = root,
        .states = states,
    };
    try analyzer.analyze(gpa);

    return try analyzer.toIr(gpa);
}
pub fn deinit(self: Ir, gpa: Allocator) void {
    gpa.free(self.regions);
    gpa.free(self.states);
    gpa.free(self.events);

    for (self.nodes) |*node| {
        for (node.edges) |*edge| {
            for (edge.cases) |*case| {
                for (case.calls) |*call| switch (call.*) {
                    .block => |*block| block.deinit(gpa),
                    else => {},
                };
                gpa.free(case.calls);
            }
            gpa.free(edge.cases);
        }
        gpa.free(node.edges);
    }
    gpa.free(self.nodes);
}

const Analyzer = struct {
    root: usize,
    states: []const Machine.State,

    out: struct {
        regions: std.ArrayList([]const u8),
        states: std.ArrayList([]const u8),
        events: std.ArrayList([]const u8),
        nodes: std.ArrayList(Analyzer.Node),
    } = .{
        .regions = .empty,
        .states = .empty,
        .events = .empty,
        .nodes = .empty,
    },

    fn toIr(self: *Analyzer, gpa: Allocator) Allocator.Error!Ir {
        defer self.out.nodes.deinit(gpa);

        var nodes: std.ArrayList(Ir.Node) = try .initCapacity(
            gpa,
            self.out.nodes.items.len,
        );

        for (self.out.nodes.items) |*node| {
            nodes.appendAssumeCapacity(try node.node(gpa));
        }

        return .{
            .name = self.states[self.root].name,
            .regions = try self.out.regions.toOwnedSlice(gpa),
            .states = try self.out.states.toOwnedSlice(gpa),
            .events = try self.out.events.toOwnedSlice(gpa),
            .nodes = try nodes.toOwnedSlice(gpa),
        };
    }

    fn analyze(self: *Analyzer, gpa: Allocator) Allocator.Error!void {
        if (self.states[self.root].body != .full) {
            return;
        }
        try self.addRegions(gpa);
        try self.addStates(gpa, self.states[self.root]);
        try self.addEvents(gpa);
        try self.addNodes(gpa);
    }

    fn addRegions(self: *Analyzer, gpa: Allocator) Allocator.Error!void {
        for (self.states[self.root].body.full.regions) |region| {
            try self.out.regions.append(gpa, region);
        }
    }
    fn addStates(
        self: *Analyzer,
        gpa: Allocator,
        state: Machine.State,
    ) Allocator.Error!void {
        switch (state.body) {
            .bare, .import => try self.out.states.append(gpa, state.name),
            .full => |full| {
                try self.out.states.append(gpa, state.name);
                for (full.states) |s| try self.addStates(gpa, self.states[s]);
            },
        }
    }

    fn addEvents(self: *Analyzer, gpa: Allocator) Allocator.Error!void {
        for (self.states[self.root].body.full.events.keys()) |event| {
            try self.out.events.append(gpa, event);
        }
    }

    fn addNodes(self: *Analyzer, gpa: Allocator) Allocator.Error!void {
        for (self.states[self.root].body.full.transitions) |t| {
            const node: *Analyzer.Node = switch (t.from) {
                .any => @panic("TODO"),
                .named => |from| for (self.out.nodes.items) |*node| switch (node.state) {
                    .any => @panic("TODO"),
                    .named => |name| if (std.mem.eql(u8, from, name)) break node,
                } else node: {
                    const node: *Analyzer.Node = try self.out.nodes.addOne(gpa);
                    node.* = .{
                        .state = .{ .named = from },
                        .edges = .empty,
                        .exhausted = false,
                    };
                    break :node node;
                },
            };
            const edge: *Analyzer.Edge = switch (t.event) {
                .any => @panic("TODO"),
                .named => |event| for (node.edges.items) |*edge| switch (edge.event) {
                    .any => @panic("TODO"),
                    .named => |name| if (std.mem.eql(u8, event, name)) break edge,
                } else edge: {
                    const edge: *Analyzer.Edge = try node.edges.addOne(gpa);
                    edge.* = .{
                        .event = .{ .named = event },
                        .cases = .empty,
                    };
                    break :edge edge;
                },
            };
            var calls: std.ArrayList(Ir.Call) = .empty;
            for (t.actions) |iden| {
                if (self.states[self.root].body.full.actions.get(iden)) |def| {
                    switch (def) {
                        .bare => try calls.append(gpa, .{ .bare = iden }),
                        .bind => |bind| try calls.append(gpa, .{
                            .bind = std.mem.trim(u8, bind, " \n\t"),
                        }),
                        .block => |block| {
                            const ptr = try calls.addOne(gpa);
                            ptr.* = .{ .block = .empty };
                            var iter = block.iterator();

                            while (iter.next()) |entry| {
                                try ptr.block.putNoClobber(
                                    gpa,
                                    entry.key_ptr.*,
                                    entry.value_ptr.*,
                                );
                            }
                        },
                    }
                } else {
                    std.log.err("Could not find <{s}> action", .{iden});
                }
            }
            try edge.cases.append(gpa, .{
                .guard = {},
                .calls = try calls.toOwnedSlice(gpa),
                .target = t.to,
            });
            node.exhausted = node.edges.items.len == self.out.events.items.len;
        }
    }

    const Node = struct {
        state: @FieldType(Ir.Node, "state"),
        edges: std.ArrayList(Analyzer.Edge),
        exhausted: bool,

        pub fn node(
            self: *Analyzer.Node,
            gpa: Allocator,
        ) Allocator.Error!Ir.Node {
            defer self.edges.deinit(gpa);

            var edges: std.ArrayList(Ir.Edge) = try .initCapacity(
                gpa,
                self.edges.items.len,
            );

            for (self.edges.items) |*edge| {
                edges.appendAssumeCapacity(try edge.edge(gpa));
            }

            return .{
                .state = self.state,
                .edges = try edges.toOwnedSlice(gpa),
                .exhausted = self.exhausted,
            };
        }
        pub fn deinit(self: *Analyzer.Node, gpa: Allocator) void {
            self.edges.deinit(gpa);
        }
    };
    const Edge = struct {
        event: @FieldType(Ir.Edge, "event"),
        cases: std.ArrayList(Case),

        pub fn edge(
            self: *Analyzer.Edge,
            gpa: Allocator,
        ) Allocator.Error!Ir.Edge {
            return .{
                .event = self.event,
                .cases = try self.cases.toOwnedSlice(gpa),
            };
        }
        pub fn deinit(self: *Analyzer.Edge, gpa: Allocator) void {
            self.cases.deinit(gpa);
        }
    };
};

pub const Node = struct {
    state: union(enum) { any, named: []const u8 },
    edges: []const Edge,
    exhausted: bool,
};

const Edge = struct {
    event: union(enum) { any, named: []const u8 },
    cases: []const Case,
};
const Call = union(enum) {
    bare: []const u8,
    bind: []const u8,
    block: std.array_hash_map.String([]const u8),
};
const Case = struct {
    guard: void,
    calls: []Call,
    target: ?[]const u8,
};

const Machine = @import("Machine.zig");
const std = @import("std");
const Allocator = std.mem.Allocator;
