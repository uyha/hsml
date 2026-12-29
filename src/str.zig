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

const std = @import("std");
const Writer = std.Io.Writer;
const ascii = std.ascii;
