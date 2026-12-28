regions: []const []const u8,
states: []const []const u8,
events: []const []const u8,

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
    };
}
pub fn deinit(self: Ir, gpa: Allocator) void {
    gpa.free(self.regions);
    gpa.free(self.states);
    gpa.free(self.events);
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

const Machine = @import("Machine.zig");
const std = @import("std");
const Allocator = std.mem.Allocator;
