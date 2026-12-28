pub fn generate(ir: Ir, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.print("regions: [{}]State = .{{\n", .{ir.regions.len});
    for (ir.regions) |region| {
        try writer.print(
            \\    .{s},
            \\
        , .{region});
    }
    try writer.print(
        \\}},
        \\
    , .{});

    try writer.print(
        \\
        \\const Machine = @This();
        \\
        \\
    , .{});

    try writer.print(
        \\pub const State = enum {{
        \\
    , .{});
    for (ir.states) |state| {
        try writer.print(
            \\    {s},
            \\
        , .{state});
    }
    try writer.print(
        \\}};
        \\
        \\
    , .{});

    try writer.print("pub const Event = enum {{\n", .{});
    for (ir.events) |event| {
        try writer.print("    {s},\n", .{event});
    }
    try writer.print(
        \\}};
        \\
        \\
    , .{});

    try writer.print(
        \\pub fn process(self: *Machine, event: Event) void {{
        \\    _ = self.processReport(event);
        \\}}
        \\pub fn processReport(self: *Machine, event: Event) bool {{
        \\    inline for (&self.regions) |*region| switch (region.*) {{
        \\
    , .{});
    for (ir.nodes) |node| {
        switch (node.state) {
            .named => |named| {
                try writer.print(
                    \\        .{s} => switch (event) {{
                    \\
                , .{named});

                for (node.edges) |edge| {
                    try writer.print(
                        \\            .{s} => {{
                        \\
                    , .{edge.event.named});

                    for (edge.cases) |case| {
                        for (case.calls) |call| {
                            std.debug.print("{s}\n", .{call});
                            try writer.print(
                                \\                {s}
                                \\
                            , .{call});
                        }
                        if (case.target) |target| {
                            try writer.print(
                                \\                region.* = .{s};
                                \\                return true;
                                \\
                            , .{target});
                        }
                    }

                    try writer.print(
                        \\            }},
                        \\
                    , .{});
                }

                if (!node.exhausted) {
                    try writer.print(
                        \\            else => return false,
                        \\
                    , .{});
                }
                try writer.print(
                    \\        }},
                    \\
                , .{});
            },
            .any => {},
        }
    }
    try writer.print(
        \\        else => return false,
        \\    }};
        \\    return false;
        \\}}
        \\
        \\const std = @import("std");
    , .{});
    try writer.flush();
}

const std = @import("std");
const Ir = @import("../Ir.zig");
