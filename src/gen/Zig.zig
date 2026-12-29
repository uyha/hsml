pub fn generate(ir: Ir, writer: *Writer) Writer.Error!void {
    try openMachine(writer, ir.name);
    try printRegions(writer, ir.regions);
    try printState(writer, ir.states);
    try printEvent(writer, ir.events);
    try printProcess(writer, ir.name, ir.nodes);

    try closeMachine(writer);
    try writer.print(
        \\
        \\fn hello() void {{
        \\    std.debug.print("{{s}}, World", .{{"Hello"}});
        \\}}
        \\
        \\const std = @import("std");
    , .{});
    try writer.flush();
}

fn openMachine(writer: *Writer, name: []const u8) Writer.Error!void {
    try writer.print(
        \\pub const {f} = struct {{
        \\
    , .{str.snakeToCamel(name)});
}
fn closeMachine(writer: *Writer) Writer.Error!void {
    try writer.print(
        \\}};
        \\
    , .{});
}
fn printRegions(writer: *Writer, regions: []const []const u8) Writer.Error!void {
    try writer.print("    regions: [{}]State = .{{\n", .{regions.len});
    for (regions) |region| {
        try writer.print(
            \\        .{s},
            \\
        , .{region});
    }
    try writer.print(
        \\    }},
        \\
        \\
    , .{});
}
fn printState(writer: *Writer, states: []const []const u8) Writer.Error!void {
    try writer.print(
        \\    pub const State = enum {{
        \\
    , .{});
    for (states) |state| {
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
fn printEvent(writer: *Writer, events: []const []const u8) Writer.Error!void {
    try writer.print("    pub const Event = enum {{\n", .{});
    for (events) |event| {
        try writer.print("        {s},\n", .{event});
    }
    try writer.print(
        \\    }};
        \\
        \\
    , .{});
}
fn printProcess(
    writer: *Writer,
    name: []const u8,
    nodes: []const Ir.Node,
) Writer.Error!void {
    try writer.print(
        \\    pub fn process(self: *{[name]f}, event: Event) void {{
        \\        _ = self.processReport(event);
        \\    }}
        \\    pub fn processReport(self: *{[name]f}, event: Event) bool {{
        \\        inline for (&self.regions) |*region| switch (region.*) {{
        \\
    , .{ .name = str.snakeToCamel(name) });
    for (nodes) |node| {
        switch (node.state) {
            .named => |named| {
                try writer.print(
                    \\            .{s} => switch (event) {{
                    \\
                , .{named});

                for (node.edges) |edge| {
                    try writer.print(
                        \\                .{s} => {{
                        \\
                    , .{edge.event.named});

                    for (edge.cases) |case| {
                        for (case.calls) |call| switch (call) {
                            .bare => |bare| try writer.print(
                                \\                    {s}();
                                \\
                            , .{bare}),
                            .bind => |bind| try writer.print(
                                \\                    {s}
                                \\
                            , .{bind}),
                        };
                        if (case.target) |target| {
                            try writer.print(
                                \\                    region.* = .{s};
                                \\                    return true;
                                \\
                            , .{target});
                        }
                    }

                    try writer.print(
                        \\                }},
                        \\
                    , .{});
                }

                if (!node.exhausted) {
                    try writer.print(
                        \\                else => return false,
                        \\
                    , .{});
                }
                try writer.print(
                    \\            }},
                    \\
                , .{});
            },
            .any => {},
        }
    }
    try writer.print(
        \\            else => return false,
        \\        }};
        \\        return false;
        \\    }}
        \\
    , .{});
}

const std = @import("std");
const Writer = std.Io.Writer;

const Ir = @import("../Ir.zig");
const str = @import("../str.zig");
