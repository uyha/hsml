const Event = @This();

name: []const u8,
definition: Definition,

pub const Definition = union(enum) {
    bare: []const u8,
    lang: Lang,
};

pub fn bare(name: []const u8, content: []const u8) Event {
    return .{
        .name = name,
        .definition = .{ .bare = content },
    };
}
pub fn lang(name: []const u8, map: Lang) Event {
    return .{
        .name = name,
        .definition = .{ .lang = map },
    };
}

pub fn format(self: *const Event, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    switch (self.definition) {
        .bare => |value| try writer.print("{s} [[{s}]]", .{ self.name, value }),
        .lang => |value| {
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

const std = @import("std");
pub const Lang = std.StringHashMapUnmanaged([]const u8);
