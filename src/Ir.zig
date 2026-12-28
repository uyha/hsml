regions: []const []const u8,
states: []const []const u8,
events: []const []const u8,
nodes: []const Node,

const Ir = @This();

pub fn init(
    gpa: Allocator,
    root: usize,
    states: []const Machine.State,
) Allocator.Error!Ir {
    return .{
        .regions = try getRegions(gpa, states[root], states),
        .states = try getStates(gpa, states[root], states),
        .events = try getEvents(gpa, states[root], states),
        .nodes = try getNodes(gpa, states[root], states),
    };
}
pub fn deinit(self: Ir, gpa: Allocator) void {
    gpa.free(self.regions);
    gpa.free(self.states);
    gpa.free(self.events);

    for (self.nodes) |*node| {
        for (node.edges) |*edge| {
            gpa.free(edge.cases);
        }
        gpa.free(node.edges);
    }
    gpa.free(self.nodes);
}

fn getRegions(
    gpa: Allocator,
    state: Machine.State,
    _: []const Machine.State,
) Allocator.Error![]const []const u8 {
    var regions: std.ArrayList([]const u8) = .empty;

    switch (state.body) {
        .full => |full| for (full.transitions) |tran| {
            if (tran.start) try regions.append(gpa, tran.from.named);
        },
        else => {},
    }

    return try regions.toOwnedSlice(gpa);
}

fn getStates(
    gpa: Allocator,
    root: Machine.State,
    states: []const Machine.State,
) Allocator.Error![]const []const u8 {
    var result: std.ArrayList([]const u8) = .empty;

    try getStatesRecursive(gpa, &result, root, states);

    return try result.toOwnedSlice(gpa);
}
fn getStatesRecursive(
    gpa: Allocator,
    output: *std.ArrayList([]const u8),
    state: Machine.State,
    states: []const Machine.State,
) Allocator.Error!void {
    switch (state.body) {
        .bare, .import => try output.append(gpa, state.name),
        .full => |full| {
            try output.append(gpa, state.name);
            for (full.states) |s| try getStatesRecursive(gpa, output, states[s], states);
        },
    }
}

fn getEvents(
    gpa: Allocator,
    state: Machine.State,
    _: []const Machine.State,
) Allocator.Error![]const []const u8 {
    var result: std.ArrayList([]const u8) = .empty;

    if (state.body == .full) for (state.body.full.events) |event| {
        try result.append(gpa, event.name);
    };

    return try result.toOwnedSlice(gpa);
}

fn getNodes(
    gpa: Allocator,
    state: Machine.State,
    _: []const Machine.State,
) Allocator.Error![]const Node {
    var nodes: std.ArrayList(ProNode) = .empty;
    defer nodes.deinit(gpa);

    if (state.body == .full) try getNodesFull(
        gpa,
        &nodes,
        state.body.full.transitions,
    );

    var result: std.ArrayList(Node) = try .initCapacity(gpa, nodes.items.len);
    for (nodes.items) |*node| {
        result.appendAssumeCapacity(try node.node(gpa));
    }

    return try result.toOwnedSlice(gpa);
}
fn getNodesFull(
    gpa: Allocator,
    output: *std.ArrayList(ProNode),
    transitions: []const Machine.Transition,
) Allocator.Error!void {
    for (transitions) |t| {
        const node: *ProNode = switch (t.from) {
            .any => @panic("TODO"),
            .named => |from| for (output.items) |*node| switch (node.state) {
                .any => @panic("TODO"),
                .named => |name| if (std.mem.eql(u8, from, name)) break node,
            } else node: {
                const node: *ProNode = try output.addOne(gpa);
                node.* = .{
                    .state = .{ .named = from },
                    .edges = .empty,
                };
                break :node node;
            },
        };
        const edge: *ProEdge = switch (t.event) {
            .any => @panic("TODO"),
            .named => |event| for (node.edges.items) |*edge| switch (edge.event) {
                .any => @panic("TODO"),
                .named => |name| if (std.mem.eql(u8, event, name)) break edge,
            } else edge: {
                const edge: *ProEdge = try node.edges.addOne(gpa);
                edge.* = .{
                    .event = .{ .named = event },
                    .cases = .empty,
                };
                break :edge edge;
            },
        };
        if (t.to) |to| {
            try edge.cases.append(gpa, .{
                .guard = {},
                .calls = {},
                .target = to,
            });
        }
    }
}

const Node = struct {
    state: union(enum) { any, named: []const u8 },
    edges: []const Edge,
};

const Edge = struct {
    event: union(enum) { any, named: []const u8 },
    cases: []const Case,
};

const Case = struct {
    guard: void,
    calls: void,
    target: ?[]const u8,
};

const ProNode = struct {
    state: @FieldType(Node, "state"),
    edges: std.ArrayList(ProEdge),

    pub fn node(self: *ProNode, gpa: Allocator) Allocator.Error!Node {
        defer self.deinit(gpa);

        var edges: std.ArrayList(Edge) = try .initCapacity(gpa, self.edges.items.len);

        for (self.edges.items) |*edge| {
            edges.appendAssumeCapacity(try edge.edge(gpa));
        }

        return .{
            .state = self.state,
            .edges = try edges.toOwnedSlice(gpa),
        };
    }
    pub fn deinit(self: *ProNode, gpa: Allocator) void {
        self.edges.deinit(gpa);
    }
};
const ProEdge = struct {
    event: @FieldType(Edge, "event"),
    cases: std.ArrayList(Case),

    pub fn edge(self: *ProEdge, gpa: Allocator) Allocator.Error!Edge {
        return .{
            .event = self.event,
            .cases = try self.cases.toOwnedSlice(gpa),
        };
    }
    pub fn deinit(self: *ProEdge, gpa: Allocator) void {
        self.cases.deinit(gpa);
    }
};

const Machine = @import("Machine.zig");
const std = @import("std");
const Allocator = std.mem.Allocator;
