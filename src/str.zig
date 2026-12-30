pub fn snakeToCamel(src: []const u8) struct {
    src: []const u8,

    pub fn format(self: @This(), writer: *Writer) Writer.Error!void {
        if (self.src.len == 0) return;

        try writer.writeByte(ascii.toUpper(self.src[0]));

        var upper_next = false;

        for (self.src[1..]) |c| {
            if (c == '_') {
                @branchHint(.unlikely);
                upper_next = true;
                continue;
            }
            try writer.writeByte(if (upper_next) ascii.toUpper(c) else c);
            upper_next = false;
        }
    }
} {
    return .{ .src = src };
}

pub fn indent(comptime sequence: []const u8, comptime source: []const u8) []const u8 {
    if (source.len == 0) {
        return "";
    }

    comptime var iter = std.mem.splitScalar(u8, source, '\n');
    comptime var result: []const u8 = sequence ++ iter.next().?;
    comptime while (iter.next()) |s| {
        if (s.len > 0) {
            result = result ++ "\n" ++ sequence.* ++ &s.*;
        } else {
            result = result ++ "\n";
        }
    };

    return result;
}

test indent {
    try t.expectEqualStrings(
        \\    a
    , indent("    ",
        \\a
    ));
    try t.expectEqualStrings(
        \\    a
        \\    b
        \\
    , indent("    ",
        \\a
        \\b
        \\
    ));
    try t.expectEqualStrings(
        \\    a
        \\    b
        \\
        \\    c
    , indent("    ",
        \\a
        \\b
        \\
        \\c
    ));
}

pub fn repeat(comptime source: []const u8, comptime times: usize) []const u8 {
    const buffer: [times][source.len]u8 = @splat(source.*);
    const result: [times * source.len]u8 = @bitCast(buffer);
    return &result;
}

test repeat {
    try t.expectEqualStrings("12 12 ", repeat("12 ", 2));
    try t.expectEqualStrings("11111", repeat("1", 5));
}

pub fn spaceIndent(comptime times: usize, comptime source: []const u8) []const u8 {
    return indent(repeat(" ", times), source);
}

const std = @import("std");
const Writer = std.Io.Writer;
const ascii = std.ascii;

const t = std.testing;
