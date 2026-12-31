ir: Ir,

const Zig = @This();

pub fn generate(ir: Ir, writer: *Writer) Writer.Error!void {
    const zig: Zig = .{ .ir = ir };

    try zig.openMachine(writer);

    try zig.printRegions(writer);
    try zig.printState(writer);
    try zig.printEvent(writer);
    try zig.printProcess(writer);

    try zig.closeMachine(writer);

    try writer.print(
        \\
        \\fn hello() void {{
        \\    std.debug.print("{{s}}, World\n", .{{"Hello"}});
        \\}}
        \\
        \\const std = @import("std");
    , .{});

    try writer.flush();
}

fn openMachine(self: Zig, writer: *Writer) Writer.Error!void {
    try writer.print(
        \\pub const {f} = struct {{
        \\
    , .{str.snakeToCamel(self.ir.name)});
}
fn closeMachine(_: Zig, writer: *Writer) Writer.Error!void {
    try writer.print(
        \\}};
        \\
    , .{});
}
fn printRegions(self: Zig, writer: *Writer) Writer.Error!void {
    try writer.print(str.spaceIndent(4, "regions: [{}]State = .{{\n"), .{
        self.ir.regions.len,
    });
    for (self.ir.regions) |region| {
        try writer.print(str.spaceIndent(8, ".{s},\n"), .{region});
    }
    try writer.print(str.spaceIndent(4, "}},\n\n"), .{});
}
fn printState(self: Zig, writer: *Writer) Writer.Error!void {
    try writer.print(
        \\    pub const State = enum {{
        \\
    , .{});
    for (self.ir.states) |state| {
        try writer.print(
            \\        {s},
            \\
        , .{state});
    }
    try writer.print(
        \\    }};
        \\
        \\
    , .{});
}
fn printEvent(self: Zig, writer: *Writer) Writer.Error!void {
    try writer.print("    pub const Event = enum {{\n", .{});
    for (self.ir.events) |event| {
        try writer.print("        {s},\n", .{event});
    }
    try writer.print(
        \\    }};
        \\
        \\
    , .{});
}
fn printProcess(self: Zig, writer: *Writer) Writer.Error!void {
    try writer.print(str.spaceIndent(4,
        \\pub fn process(self: *{[name]f}, event: Event) void {{
        \\    _ = self.processRegions(event);
        \\}}
        \\pub fn processReduced(self: *{[name]f}, event: Event) bool {{
        \\    return @reduce(.Or, self.processRegions(event));
        \\}}
        \\pub fn processRegions(self: *{[name]f}, event: Event) @Vector({[regions]}, bool) {{
        \\    var result: @Vector({[regions]}, bool) = @splat(false);
        \\    inline for (&self.regions, 0..) |*region, i| region: switch (region.*) {{
        \\
    ), .{
        .name = str.snakeToCamel(self.ir.name),
        .regions = self.ir.regions.len,
    });
    for (self.ir.nodes) |node| {
        switch (node.state) {
            .named => |named| {
                try writer.print(str.spaceIndent(12,
                    \\.{s} => switch (event) {{
                    \\
                ), .{named});

                for (node.edges) |edge| {
                    try writer.print(str.spaceIndent(16,
                        \\.{s} => {{
                        \\
                    ), .{edge.event.named});

                    for (edge.cases) |case| {
                        for (case.calls) |call| switch (call) {
                            .bare => |bare| try writer.print(str.spaceIndent(20,
                                \\{s}();
                                \\
                            ), .{bare}),
                            .bind => |bind| try writer.print(str.spaceIndent(20,
                                \\{s}
                                \\
                            ), .{bind}),
                            .block => |block| if (block.get("zig")) |content| {
                                try writer.print(
                                    str.spaceIndent(20,
                                        \\{s}
                                        \\
                                    ),
                                    .{content},
                                );
                            },
                        };
                        if (case.target) |target| {
                            try writer.print(str.spaceIndent(20,
                                \\region.* = .{s};
                                \\result[i] = true;
                                \\break :region;
                                \\
                            ), .{target});
                        }
                    }

                    try writer.print(str.spaceIndent(16, "}},\n"), .{});
                }

                if (!node.exhausted) {
                    try writer.print(str.spaceIndent(16,
                        \\else => {{}},
                        \\
                    ), .{});
                }
                try writer.print(
                    \\            }},
                    \\
                , .{});
            },
            .any => {},
        }
    }
    try writer.print(str.spaceIndent(4,
        \\        else => {{}},
        \\    }};
        \\    return result;
        \\}}
        \\
    ), .{});
}

const std = @import("std");
const Writer = std.Io.Writer;

const Ir = @import("../Ir.zig");
const str = @import("../str.zig");
