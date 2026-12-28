pub fn main(init: Init) !void {
    // _ = init;
    var sandbox: @import("sandbox.zig") = .{};
    _ = sandbox.process(.green);

    try generate(init);
}

fn generate(init: Init) !void {
    const arena = init.arena.allocator();
    var reader: std.Io.Reader = .fixed(
        \\simple {
        \\  events { red, yellow, green, speed },
        \\  states { pausing, accelerating },
        \\  transitions {
        \\    *(pausing, green) goto accelerating,
        \\
        \\     (accelerating, red) goto pausing,
        \\     (accelerating, yellow) goto pausing,
        \\  },
        \\}
    );

    var start: std.Io.Timestamp = .now(init.io, .awake);
    const scanner: hsml.Scanner = try .scan(init.gpa, &reader);
    defer scanner.deinit(init.gpa);
    std.debug.print("Scanning took {f}\n", .{start.untilNow(init.io, .awake)});

    start = .now(init.io, .awake);
    const tree: hsml.Tree = try .parse(arena, scanner.content, scanner.tokens);
    std.debug.print("Parsing took {f}\n", .{start.untilNow(init.io, .awake)});

    start = .now(init.io, .awake);
    const machine: hsml.Machine = try .walk(arena, .{
        .content = scanner.content,
        .tokens = scanner.tokens,

        .root = tree.root,
        .eof = tree.eof,
        .nodes = tree.nodes,
    });
    std.debug.print("Walking took {f}\n", .{start.untilNow(init.io, .awake)});

    var buffer: [1024]u8 = undefined;
    var stdout = std.Io.File.stdout();
    var stdout_writer = stdout.writer(init.io, &buffer);
    const writer: *std.Io.Writer = &stdout_writer.interface;

    start = .now(init.io, .awake);
    const ir: hsml.Ir = try .init(init.gpa, machine.root, machine.states);
    defer ir.deinit(init.gpa);
    std.debug.print("Ir took {f}\n", .{start.untilNow(init.io, .awake)});
    std.debug.print("\n", .{});

    start = .now(init.io, .awake);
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
        \\pub fn process(self: *Machine, event: Event) bool {{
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

                    for (edge.cases) |case| if (case.target) |target| {
                        try writer.print(
                            \\                region.* = .{s};
                            \\                return true;
                            \\
                        , .{target});
                    };

                    try writer.print(
                        \\            }},
                        \\
                    , .{});
                }

                try writer.print(
                    \\            else => return false,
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
    , .{});
    try writer.flush();

    std.debug.print("Generate took {f}\n", .{start.untilNow(init.io, .awake)});
}

const hsml = @import("hsml");

const std = @import("std");
const Init = std.process.Init;
