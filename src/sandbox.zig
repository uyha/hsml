regions: [1]State = .{
    .pausing,
},

const Machine = @This();

pub const State = enum {
    simple,
    pausing,
    accelerating,
};

pub const Event = enum {
    red,
    yellow,
    green,
    speed,
};

pub fn process(self: *Machine, event: Event) bool {
    inline for (&self.regions) |*region| switch (region.*) {
        .pausing => switch (event) {
            .green => {
                std.debug.print("{s}\n", .{"Hello World"});
                region.* = .accelerating;
                return true;
            },
            else => return false,
        },
        .accelerating => switch (event) {
            .red => {
                region.* = .pausing;
                return true;
            },
            .yellow => {
                region.* = .pausing;
                return true;
            },
            .green => {
                region.* = .pausing;
                return true;
            },
            .speed => {
                region.* = .pausing;
                return true;
            },
        },
        else => return false,
    };
    return false;
}

const std = @import("std");

