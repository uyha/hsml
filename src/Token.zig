const Token = @This();

pub const Type = enum {
    colon,
    star,
    comma,

    brace_open,
    brace_close,

    paren_open,
    paren_close,

    when,
    from,
    call,
    goto,

    not,
    @"and",
    @"or",

    underscore,
    identifier,

    string_open,
    string_content,
    string_close,

    eof,

    unexpected,

    pub fn format(self: Type, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s}", .{switch (self) {
            .colon => ":",
            .star => "*",
            .comma => ",",
            .brace_open => "{",
            .brace_close => "}",
            .paren_open => "(",
            .paren_close => ")",
            .string_open => "[[",
            .string_close => "]]",
            .underscore => "_",
            .when,
            .from,
            .call,
            .goto,
            .not,
            .@"and",
            .@"or",
            => |keyword| @tagName(keyword),
            else => |other| return try writer.print("{}", .{other}),
        }});
    }
};

type: Type,
pos: usize,
len: usize,

cursor: Cursor,

pub fn lexeme(self: Token, content: []const u8) []const u8 {
    return content[self.pos .. self.pos + self.len];
}

const Cursor = @import("Cursor.zig");

const std = @import("std");
